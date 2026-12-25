import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account.dart';
import 'cloud.dart';
import 'db/database.dart';
import 'db/sync_db.dart';
import 'photo_storage.dart';
import 'product_recognizer.dart';
import 'providers.dart';

class SyncStatus {
  const SyncStatus({this.running = false, this.last, this.error});
  final bool running;

  /// Última vez que quedó todo igualado.
  final DateTime? last;
  final String? error;
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);

/// Iguala este celular con su tienda cuando hay internet. La app nunca espera
/// por esto: siempre trabaja con lo que tiene guardado.
class SyncController extends Notifier<SyncStatus> {
  static const _every = Duration(seconds: 45);
  static const _afterChange = Duration(seconds: 4);

  StreamSubscription<void>? _changes;
  Timer? _soon, _periodic;
  Future<void>? _current;

  AppDatabase get _db => ref.read(dbProvider);
  Cloud get _cloud => ref.read(cloudProvider)!;

  bool get _ready {
    final a = ref.read(accountProvider);
    return ref.read(cloudProvider) != null && a != null && !a.signedOut;
  }

  @override
  SyncStatus build() {
    ref.onDispose(stop);
    return const SyncStatus();
  }

  /// La app está a la vista: igualar ahora, tras cada cambio y cada rato.
  Future<void> start() async {
    if (ref.read(cloudProvider) == null) return;
    final last = int.tryParse(await _db.getSetting('sync_last') ?? '');
    stop();
    if (last != null) {
      state = SyncStatus(last: DateTime.fromMillisecondsSinceEpoch(last));
    }
    _changes = _db.tableUpdates().listen((_) {
      _soon?.cancel();
      _soon = Timer(_afterChange, _ifNeeded);
    });
    _periodic = Timer.periodic(_every, (_) => sync());
    unawaited(sync());
  }

  void stop() {
    _changes?.cancel();
    _soon?.cancel();
    _periodic?.cancel();
  }

  /// Recibir también escribe: solo sale a internet si hay algo propio.
  Future<void> _ifNeeded() async {
    if (!_ready || _current != null) return;
    final role = ref.read(accountProvider)!.role;
    if ((await _db.localChanges(role, limit: 1)).isNotEmpty) await sync();
  }

  /// Nunca hay dos a la vez: quien llega después espera a la que está.
  Future<void> sync() => _current ??= _run().whenComplete(() {
    _current = null;
  });

  Future<void> _run() async {
    if (!_ready) return;
    state = SyncStatus(running: true, last: state.last);
    try {
      await ref.read(accountProvider.notifier).refresh(quiet: false);
      if (!_ready) return;
      final account = ref.read(accountProvider)!;
      await _push(account.role);
      await _pull(account.role);
      final photos = await _sharePhotos(account.storeId);
      final now = DateTime.now();
      await _db.saveSetting('sync_last', '${now.millisecondsSinceEpoch}');
      state = SyncStatus(last: now);
      if (photos) ProductRecognizer.ensureFingerprints(_db).ignore();
    } on CloudException catch (e) {
      state = SyncStatus(last: state.last, error: e.message);
    } catch (_) {
      state = SyncStatus(
        last: state.last,
        error: 'No se pudo actualizar. Se intentará otra vez.',
      );
    } finally {
      if (state.running) state = SyncStatus(last: state.last);
    }
  }

  Future<void> _push(String role) async {
    // Un envío que se cortó se repite IGUAL, con su mismo número: si la nube
    // ya lo tenía, no descuenta el stock otra vez.
    final saved = await _db.getSetting('sync_pending');
    if (saved != null) {
      final j = jsonDecode(saved) as Map<String, dynamic>;
      await _send(j['batch'] as String, [
        for (final c in j['changes'] as List)
          LocalChange.fromJson(c as Map<String, dynamic>),
      ]);
    }
    while (true) {
      final changes = await _db.localChanges(role);
      if (changes.isEmpty) return;
      final batch = newId();
      await _db.saveSetting(
        'sync_pending',
        jsonEncode({
          'batch': batch,
          'changes': [for (final c in changes) c.toJson()],
        }),
      );
      await _send(batch, changes);
    }
  }

  Future<void> _send(String batch, List<LocalChange> changes) async {
    final results = await _cloud.push(batch, [
      for (final c in changes) c.toRequest(),
    ]);
    await _db.transaction(() async {
      await _db.applyPushResult(changes, results);
      await _db.deleteSetting('sync_pending');
    });
  }

  Future<void> _pull(String role) async {
    if (await _db.getSetting('sync_role') != role) {
      // Otra clase de cuenta ve otras cosas: recibir todo de nuevo.
      await _db.forgetSeqs();
      await _db.deleteSetting('sync_cursor');
      await _db.saveSetting('sync_role', role);
    }
    var cursor = int.parse(await _db.getSetting('sync_cursor') ?? '0');
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final page = await _cloud.pull(cursor);
      rows.addAll(page.rows);
      if (page.last == cursor && rows.isEmpty) return;
      cursor = page.last;
      if (!page.more) break;
    }
    await _db.applyPull(rows);
    await _db.saveSetting('sync_cursor', '$cursor');
  }

  /// Sube y baja fotos. Una que falla no frena a las demás. Devuelve si llegó
  /// alguna nueva.
  Future<bool> _sharePhotos(String storeId) async {
    final shared = await _db.sharedPhotos();
    var arrived = false;
    for (final name in await _db.photosInUse()) {
      final file = PhotoStorage.instance.resolve(name);
      final here = file.existsSync();
      if (here && shared.contains(name)) continue;
      if (here) {
        await _cloud.uploadPhoto(storeId, name, file);
      } else {
        final bytes = await _cloud.downloadPhoto(storeId, name);
        // Quien la tiene quizás no la subió todavía.
        if (bytes == null) continue;
        final part = File('${file.path}.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
        arrived = true;
      }
      await _db.markPhoto(name);
    }
    if (arrived) _db.notifyAll();
    return arrived;
  }
}
