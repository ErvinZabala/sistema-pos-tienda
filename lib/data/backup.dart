import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'db/database.dart';
import 'transfer_file.dart';

/// Qué trae una copia de seguridad, para mostrarlo antes de restaurar.
typedef BackupInfo = ({
  DateTime createdAt,
  String storeName,
  int products,
  int sales,
  int schema,
});

/// Copia de TODA la tienda en un .zip: la base de datos completa y las fotos.
/// No lleva lo propio del celular (PIN, cuenta).
class Backup {
  Backup._();
  static const _info = 'respaldo.json';
  static const _data = 'tienda.sqlite';
  static const _app = 'sistema_pos_tienda_copia';
  static const _maxData = 500 * 1024 * 1024;

  /// Escribe la copia en [path].
  static Future<BackupInfo> create(
    AppDatabase db,
    String path, {
    required String photosDir,
  }) async {
    if (!db.actor.canEdit) {
      throw DbValidationException('Para hacer eso hay que poner el PIN.');
    }
    final tmp = File('$path.sqlite');
    if (tmp.existsSync()) tmp.deleteSync();
    try {
      // Una foto exacta de la base, aunque alguien la esté usando.
      await db.customStatement('VACUUM INTO ?', [tmp.path]);
      final (info, photos) = await _open(tmp, (copy) async {
        await copy.customStatement('PRAGMA secure_delete = ON');
        await (copy.delete(
          copy.storeSettings,
        )..where((s) => s.key.isIn(AppDatabase.deviceSettings))).go();
        await copy.delete(copy.syncRows).go();
        return (await _describe(copy), await _photosOf(copy));
      });
      final zip = ZipFileEncoder()..create(path);
      try {
        final json = utf8.encode(
          jsonEncode({
            'app': _app,
            'createdAt': info.createdAt.millisecondsSinceEpoch,
            'storeName': info.storeName,
            'products': info.products,
            'sales': info.sales,
            'schema': info.schema,
          }),
        );
        zip.addArchiveFile(ArchiveFile(_info, json.length, json));
        zip.addFileSync(tmp, _data);
        for (final name in photos) {
          await Future<void>.delayed(Duration.zero);
          final f = File(p.join(photosDir, name));
          if (f.existsSync()) {
            zip.addFileSync(f, 'fotos/$name', ZipFileEncoder.store);
          }
        }
      } finally {
        zip.closeSync();
      }
      return info;
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  static Future<bool> isBackup(String path) async {
    try {
      final input = InputFileStream(path);
      try {
        return ZipDecoder().decodeStream(input).find(_info) != null;
      } finally {
        input.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  /// Qué trae el archivo. Lanza [DbValidationException] si no sirve.
  static Future<BackupInfo> read(String path) async {
    final BackupInfo info;
    try {
      final input = InputFileStream(path);
      try {
        final zip = ZipDecoder().decodeStream(input);
        final entry = zip.find(_info);
        final data = zip.find(_data);
        if (entry == null || entry.size > 10000 || data == null) {
          throw const FormatException();
        }
        final j = jsonDecode(utf8.decode(entry.readBytes()!)) as Map;
        if (j['app'] != _app) throw const FormatException();
        info = (
          createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
          storeName: j['storeName'] as String,
          products: j['products'] as int,
          sales: j['sales'] as int,
          schema: j['schema'] as int,
        );
      } finally {
        input.closeSync();
      }
    } catch (_) {
      throw DbValidationException(
        'Ese archivo no es una copia de seguridad de esta app o está '
        'incompleto.',
      );
    }
    return info;
  }

  /// Reemplaza lo que hay en este celular por lo de la copia, todo o nada.
  static Future<void> restore(
    AppDatabase db,
    String path, {
    required String photosDir,
    required String tempDir,
  }) async {
    if (!db.actor.canCustomize) {
      throw DbValidationException(
        'Solo una cuenta principal puede restaurar una copia.',
      );
    }
    final info = await read(path);
    if (info.schema > db.schemaVersion) {
      throw DbValidationException(
        'La copia se hizo con una versión más nueva de la app. Actualice la '
        'app en este celular.',
      );
    }
    final tmp = File(p.join(tempDir, 'restaurar_${newId()}.sqlite'));
    try {
      final Set<String> photos;
      try {
        final input = InputFileStream(path);
        try {
          final entry = ZipDecoder().decodeStream(input).find(_data)!;
          if (entry.size > _maxData) throw const FormatException();
          tmp.writeAsBytesSync(entry.readBytes()!);
        } finally {
          input.closeSync();
        }
        // Al abrirla se pone al día si es de una versión anterior.
        photos = await _open(tmp, (copy) async {
          final check = await copy.customSelect('PRAGMA quick_check').get();
          final broken = await copy
              .customSelect('PRAGMA foreign_key_check')
              .get();
          if (check.first.data.values.first != 'ok' || broken.isNotEmpty) {
            throw const FormatException();
          }
          final photos = await _photosOf(copy);
          if (photos.any((n) => !isPhotoName(n))) throw const FormatException();
          return photos;
        });
      } catch (_) {
        throw DbValidationException(
          'La copia está dañada. No se cambió nada en este celular.',
        );
      }
      await TransferFile.extractPhotos(
        path,
        names: photos,
        photosDir: photosDir,
      );
      await db.customStatement('ATTACH DATABASE ? AS copia', [tmp.path]);
      try {
        await db.transaction(() async {
          await db.customStatement('PRAGMA defer_foreign_keys = ON');
          await db.clearShop();
          final device = [for (final k in AppDatabase.deviceSettings) "'$k'"]
              .join(',');
          for (final t in db.allTables) {
            if (t == db.syncRows) continue;
            final cols = t.$columns.map((c) => '"${c.name}"').join(', ');
            await db.customStatement(
              'INSERT OR REPLACE INTO "${t.actualTableName}" ($cols) '
              'SELECT $cols FROM copia."${t.actualTableName}"'
              '${t == db.storeSettings ? ' WHERE key NOT IN ($device)' : ''}',
            );
          }
        });
      } finally {
        await db.customStatement('DETACH DATABASE copia');
      }
      db.notifyAll();
    } finally {
      for (final end in ['', '-wal', '-shm', '-journal']) {
        final f = File('${tmp.path}$end');
        if (f.existsSync()) f.deleteSync();
      }
    }
  }

  static Future<T> _open<T>(
    File file,
    Future<T> Function(AppDatabase copy) action,
  ) async {
    final before = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final copy = AppDatabase(NativeDatabase(file));
    try {
      return await action(copy);
    } finally {
      await copy.close();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = before;
    }
  }

  static Future<BackupInfo> _describe(AppDatabase db) async {
    Future<int> count(String table) async =>
        (await db
                .customSelect(
                  'SELECT COUNT(*) AS n FROM $table WHERE deleted_at IS NULL',
                )
                .getSingle())
            .read<int>('n');
    return (
      createdAt: DateTime.now(),
      storeName: await db.getSetting(AppDatabase.storeNameKey) ?? '',
      products: await count('products'),
      sales: await count('sales'),
      schema: db.schemaVersion,
    );
  }

  static Future<Set<String>> _photosOf(AppDatabase db) async => {
    for (final r
        in await db
            .customSelect(
              'SELECT local_path AS f FROM product_photos '
              'WHERE deleted_at IS NULL UNION '
              'SELECT photo_path FROM missed_lookups '
              'WHERE done_at IS NULL AND photo_path IS NOT NULL',
            )
            .get())
      r.read<String>('f'),
  };
}
