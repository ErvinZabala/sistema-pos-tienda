import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'db/database.dart' show newId;

/// Guarda las fotos de productos dentro de la app, achicadas a ~1024 px.
/// En la base de datos solo se guarda el nombre del archivo (ruta relativa),
/// así las rutas siguen valiendo aunque Android mueva la carpeta de la app.
class PhotoStorage {
  PhotoStorage._(this._dir);
  final Directory _dir;

  static late PhotoStorage instance;

  static Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'photos'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    instance = PhotoStorage._(dir);
  }

  /// Para pruebas: usar otra carpeta.
  static void initAt(Directory dir) => instance = PhotoStorage._(dir);

  String get path => _dir.path;

  File resolve(String relativePath) => File(p.join(_dir.path, relativePath));

  /// Copia una foto ya guardada con otro nombre. Devuelve el nuevo.
  Future<String> duplicate(String relativePath) async {
    final name = '${newId()}${p.extension(relativePath)}';
    await resolve(relativePath).copy(p.join(_dir.path, name));
    return name;
  }

  void remove(String relativePath) => resolve(relativePath).delete().ignore();

  /// Copia y comprime la foto elegida. Devuelve la ruta relativa.
  Future<String> importPhoto(String sourcePath) async {
    final name = '${newId()}.jpg';
    final target = p.join(_dir.path, name);
    final result = await FlutterImageCompress.compressAndGetFile(
      sourcePath,
      target,
      minWidth: 1024,
      minHeight: 1024,
      quality: 75,
      format: CompressFormat.jpeg,
    );
    if (result == null) {
      // Si la compresión falla, se guarda la original para no perder la foto.
      await File(sourcePath).copy(target);
    }
    return name;
  }
}
