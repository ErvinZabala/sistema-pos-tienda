import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/database.dart';
import 'providers.dart';

enum Access {
  /// Sin PIN: quien abre la app puede hacer de todo, como siempre.
  open,

  /// Consulta precios y vende. No cambia nada.
  worker,

  /// Puso el PIN: puede hacer de todo hasta que la app se vuelva a cerrar.
  unlocked,
}

final workerModeProvider = NotifierProvider<WorkerMode, Access>(WorkerMode.new);

/// Quién usa la app ahora, contando su cuenta y el modo trabajador.
final actorProvider = NotifierProvider<CurrentActor, Actor>(CurrentActor.new);

class CurrentActor extends Notifier<Actor> {
  @override
  Actor build() => ref.read(dbProvider).actor;

  void set(Actor a) {
    ref.read(dbProvider).actor = a;
    state = a;
  }
}

/// Si quien usa la app ahora puede cambiar cosas.
final canEditProvider = Provider<bool>(
  (ref) => ref.watch(actorProvider).canEdit,
);

/// Si con el PIN podría hacer más cosas.
final canUnlockProvider = Provider<bool>((ref) {
  ref.watch(actorProvider);
  return ref.watch(workerModeProvider) == Access.worker &&
      ref.read(workerModeProvider.notifier).person.canEdit;
});

/// Modo trabajador: en este celular, para cambiar algo hay que poner el PIN.
class WorkerMode extends Notifier<Access> {
  static const _key = 'worker_mode';
  static const pinLength = 4;
  static const defaultName = 'Trabajador';

  /// Intentos seguidos antes de hacer esperar.
  static const maxTries = 5;
  static const waitTime = Duration(minutes: 1);

  /// Tiempo fuera de la app tras el cual hay que volver a poner el PIN.
  static const relockAfter = Duration(minutes: 5);

  Map<String, dynamic>? _data;
  DateTime? _leftAt;

  AppDatabase get _db => ref.read(dbProvider);

  Actor _person = Actor.owner;

  /// La persona dueña de la sesión en este celular, sin el modo trabajador.
  Actor get person => _person;
  set person(Actor a) {
    _person = a;
    _set(state);
  }

  String get workerName => _data?['name'] as String? ?? '';

  @override
  Access build() => Access.open;

  /// Al abrir la app, antes de mostrar nada.
  Future<void> load() async {
    final saved = await _db.getSetting(_key);
    if (saved == null) return;
    _data = jsonDecode(saved) as Map<String, dynamic>;
    _set(Access.worker);
  }

  /// Ocho números para entrar si se olvida el PIN.
  static String newRecoveryCode() {
    final r = Random.secure();
    return [for (var i = 0; i < 8; i++) r.nextInt(10)].join();
  }

  /// Activa el modo o cambia sus datos.
  Future<void> activate({
    required String name,
    required String pin,
    required String recoveryCode,
  }) async {
    _checkUnlocked();
    final r = Random.secure();
    final salt = base64Encode([for (var i = 0; i < 16; i++) r.nextInt(256)]);
    await _save({
      'name': name.trim(),
      'salt': salt,
      'pin': _hash(pin, salt),
      'recovery': _hash(recoveryCode, salt),
      'fails': 0,
    });
    _set(Access.worker);
  }

  Future<void> deactivate() async {
    _checkUnlocked();
    await _db.deleteSetting(_key);
    _data = null;
    _set(Access.open);
  }

  /// Entra con el PIN. Si no se puede, lanza [DbValidationException].
  Future<void> unlock(String pin) => _enter(pin, 'pin', 'Ese no es el PIN.');

  Future<void> recover(String code) => _enter(
    code.replaceAll(RegExp(r'\D'), ''),
    'recovery',
    'Ese no es el código.',
  );

  Future<void> _enter(String secret, String field, String wrong) async {
    final d = _data!;
    final until = DateTime.fromMillisecondsSinceEpoch(d['until'] as int? ?? 0);
    final wait = until.difference(DateTime.now());
    // Más que la espera normal: cambiaron la hora del celular.
    if (!wait.isNegative && wait <= waitTime) {
      throw DbValidationException(
        'Muchos intentos. Espere ${wait.inSeconds + 1} segundos.',
      );
    }
    if (_hash(secret, d['salt'] as String) == d[field]) {
      await _save({...d, 'fails': 0, 'until': 0});
      _set(Access.unlocked);
      return;
    }
    final fails = (d['fails'] as int) + 1;
    await _save({
      ...d,
      'fails': fails,
      if (fails >= maxTries)
        'until': DateTime.now().add(waitTime).millisecondsSinceEpoch,
    });
    throw DbValidationException(
      fails >= maxTries
          ? '$wrong Espere un minuto para probar otra vez.'
          : wrong,
    );
  }

  /// Vuelve al modo trabajador sin esperar.
  void lock() {
    if (state == Access.unlocked) _set(Access.worker);
  }

  void left([DateTime? now]) => _leftAt = now ?? DateTime.now();

  /// Volvió a la app. True si pasó mucho tiempo y se bloqueó sola.
  bool cameBack([DateTime? now]) {
    final left = _leftAt;
    _leftAt = null;
    if (state != Access.unlocked || left == null) return false;
    if ((now ?? DateTime.now()).difference(left) < relockAfter) return false;
    lock();
    return true;
  }

  void _checkUnlocked() {
    if (state == Access.worker) {
      throw DbValidationException('Primero ponga el PIN.');
    }
  }

  Future<void> _save(Map<String, dynamic> d) async {
    await _db.saveSetting(_key, jsonEncode(d));
    _data = d;
  }

  void _set(Access a) {
    ref
        .read(actorProvider.notifier)
        .set(
          a == Access.worker
              ? Actor(
                  id: 'local-helper',
                  name: workerName.isEmpty ? defaultName : workerName,
                  role: 'helper',
                )
              : _person,
        );
    state = a;
  }

  static String _hash(String secret, String salt) {
    List<int> bytes = utf8.encode('$salt:$secret');
    for (var i = 0; i < 2000; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }
}
