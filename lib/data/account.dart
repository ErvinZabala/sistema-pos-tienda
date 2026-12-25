import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/cloud_config.dart';
import 'cloud.dart';
import 'db/database.dart';
import 'db/sync_db.dart';
import 'providers.dart';
import 'worker_mode.dart';

/// Null: esta app no tiene nube configurada y funciona sin cuentas.
final cloudProvider = Provider<Cloud?>(
  (_) => kCloudEnabled ? SupabaseCloud() : null,
);

String roleLabel(String role) => switch (role) {
  'owner' => 'Principal',
  'manager' => 'Encargado',
  _ => 'Trabajador',
};

/// Entrar borraría lo que hay en este celular: hay que preguntar antes.
class ReplaceShopNeeded implements Exception {}

/// La cuenta de este celular. Se guarda en él para entrar sin internet.
class Account {
  const Account({
    required this.memberId,
    required this.name,
    required this.role,
    required this.storeId,
    this.signedOut = false,
  });
  final String memberId;
  final String name;
  final String role;
  final String storeId;

  /// Cerró sesión: el celular sigue siendo de esa tienda, pero hay que entrar.
  final bool signedOut;

  String get roleName => roleLabel(role);

  Actor get actor => Actor(id: memberId, name: name, role: role);

  Account copyWith({bool? signedOut}) => Account(
    memberId: memberId,
    name: name,
    role: role,
    storeId: storeId,
    signedOut: signedOut ?? this.signedOut,
  );

  String toJson() => jsonEncode({
    'memberId': memberId,
    'name': name,
    'role': role,
    'storeId': storeId,
    'signedOut': signedOut,
  });

  static Account? parse(String? s) {
    if (s == null) return null;
    final j = jsonDecode(s) as Map<String, dynamic>;
    return Account(
      memberId: j['memberId'] as String,
      name: j['name'] as String,
      role: j['role'] as String,
      storeId: j['storeId'] as String,
      signedOut: j['signedOut'] as bool,
    );
  }
}

final accountProvider = NotifierProvider<AccountController, Account?>(
  AccountController.new,
);

/// Null: este celular todavía no se unió a ninguna tienda y se usa como hasta
/// ahora, sin cuenta.
class AccountController extends Notifier<Account?> {
  static const _key = 'account';

  AppDatabase get _db => ref.read(dbProvider);
  Cloud get _cloud => ref.read(cloudProvider)!;

  @override
  Account? build() => null;

  /// Al abrir la app, antes de mostrar nada.
  Future<void> load() async {
    if (ref.read(cloudProvider) == null) return;
    _set(Account.parse(await _db.getSetting(_key)));
  }

  /// Con internet, revisa si cambió el nombre o el tipo de cuenta, o si se la
  /// quitaron. Sin internet se sigue con lo guardado; con [quiet] en false,
  /// además avisa del error.
  Future<void> refresh({bool quiet = true}) async {
    final current = state;
    if (current == null || current.signedOut) return;
    try {
      if (!_cloud.hasSession) {
        return await _save(current.copyWith(signedOut: true));
      }
      final remote = await _cloud.myAccount();
      // Mientras tanto pudo cerrar sesión.
      if (state != current) return;
      if (remote == null || remote.storeId != current.storeId) {
        await signOut();
      } else {
        await _join(remote);
      }
    } on CloudException {
      // Se intentará la próxima vez.
      if (!quiet) rethrow;
    }
  }

  Future<void> createStore({
    required String storeName,
    required String myName,
    required String email,
    required String password,
  }) async {
    await _signUp(email, password);
    await _cloud.createStore(storeName, myName);
    await _enter();
  }

  /// Entrar a la tienda de otra persona con el código que ella le dio.
  Future<void> joinStore({
    required String code,
    required String email,
    required String password,
  }) async {
    await _signUp(email, password);
    await _cloud.joinStore(code);
    await _enter();
  }

  Future<void> _signUp(String email, String password) async {
    if (!await _cloud.signUp(email, password)) {
      // Quizás un intento anterior se cortó a la mitad: seguir con esa cuenta.
      try {
        await _cloud.signIn(email, password);
      } on CloudException catch (e) {
        if (e.offline) rethrow;
        throw const CloudException(
          'Ese correo ya tiene una cuenta. Vuelva y toque "Ya tengo cuenta".',
        );
      }
    }
  }

  Future<void> signIn(String email, String password) async {
    await _cloud.signIn(email, password);
    await _enter();
  }

  /// Aceptó reemplazar lo de este celular (tras [ReplaceShopNeeded]).
  Future<void> replaceShop() => _enter(replace: true);

  /// No aceptó: este celular sigue como estaba.
  Future<void> cancelReplace() => _cloud.signOut();

  Future<void> _enter({bool replace = false}) async {
    final remote = await _cloud.myAccount();
    if (remote == null) {
      await _cloud.signOut();
      throw const CloudException(
        'Esa cuenta no pertenece a ninguna tienda. Si iba a crear una, '
        'vuelva y toque "Crear mi tienda" con el mismo correo.',
      );
    }
    final here = state?.storeId;
    if (here != null && here != remote.storeId) {
      await _cloud.signOut();
      throw const CloudException(
        'Este celular tiene los productos de otra tienda. Entre con una '
        'cuenta de esa tienda.',
      );
    }
    // Celular nuevo en una tienda que ya existe: se llena con lo de ella. Si
    // la tienda recién se creó, al revés: lo de aquí es lo de la tienda.
    if (here == null && (remote.lastSeq > 0 || remote.role != 'owner')) {
      if (!replace && await _db.hasOwnShop()) throw ReplaceShopNeeded();
      await _db.transaction(() async {
        await _db.customStatement('PRAGMA defer_foreign_keys = ON');
        await _db.clearShop();
        await _db.deleteSetting('sync_cursor');
        await _db.deleteSetting('sync_pending');
      });
      ref.read(cartProvider.notifier).clear();
      _db.notifyAll();
    }
    await _join(remote);
  }

  Future<void> _join(CloudAccount r) async {
    if (await _db.getSetting(AppDatabase.storeNameKey) != r.storeName) {
      await _db.saveSetting(AppDatabase.storeNameKey, r.storeName);
    }
    final next = Account(
      memberId: r.memberId,
      name: r.name,
      role: r.role,
      storeId: r.storeId,
    );
    if (next.toJson() != state?.toJson()) await _save(next);
  }

  Future<void> signOut() async {
    final current = state;
    await _cloud.signOut();
    if (current != null) await _save(current.copyWith(signedOut: true));
  }

  /// Cambia el nombre de la tienda; con cuenta, también en la nube.
  Future<void> renameStore(String name) async {
    final clean = _db.checkStoreName(name);
    if (state != null) await _cloud.renameStore(clean);
    await _db.saveSetting(AppDatabase.storeNameKey, clean);
  }

  Future<void> _save(Account a) async {
    await _db.saveSetting(_key, a.toJson());
    _set(a);
  }

  void _set(Account? a) {
    // Desde aquí el registro de movimientos dice quién hizo cada cambio.
    ref.read(workerModeProvider.notifier).person = a?.actor ?? Actor.owner;
    state = a;
  }
}
