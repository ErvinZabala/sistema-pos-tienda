import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';

import 'db/database.dart' show newId;
import 'photo_storage.dart';

/// Error al quitar el fondo, con mensaje para mostrar al usuario.
class BackgroundRemovalException implements Exception {
  BackgroundRemovalException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Quita el fondo de la foto de un producto, **dentro del celular**
/// (Google ML Kit Subject Segmentation, sin internet salvo la primera
/// descarga del modelo).
///
/// El resultado se recorta al producto, se centra en un cuadro blanco con
/// margen y se guarda como JPEG: todas las fotos quedan parejas en las listas.
class BackgroundRemover {
  BackgroundRemover._();

  static const _outputSize = 1024;
  static const _alphaThreshold = 24; // 0–255: píxeles "parte del producto"
  static const _marginRatio = 0.08; // 8 % de margen alrededor

  static SubjectSegmenter? _segmenter;
  static SubjectSegmenter get _seg => _segmenter ??= SubjectSegmenter(
    options: SubjectSegmenterOptions(
      enableForegroundBitmap: true,
      enableForegroundConfidenceMask: false,
      enableMultipleSubjects: SubjectResultOptions(
        enableConfidenceMask: false,
        enableSubjectBitmap: false,
      ),
    ),
  );

  /// Procesa la foto [relativePath] (ya guardada por [PhotoStorage]) y
  /// devuelve la ruta relativa de una NUEVA foto sin fondo.
  static Future<String> process(String relativePath) async {
    final source = PhotoStorage.instance.resolve(relativePath);

    final Uint8List? cutoutPng;
    try {
      final result = await _seg.processImage(
        InputImage.fromFilePath(source.path),
      );
      cutoutPng = result.foregroundBitmap;
    } on PlatformException catch (e) {
      final msg = (e.message ?? '').toLowerCase();
      if (msg.contains('download') || msg.contains('module')) {
        throw BackgroundRemovalException(
          'El celular está descargando la herramienta para quitar fondos. '
          'Conéctese a internet y pruebe de nuevo en un momento.',
        );
      }
      throw BackgroundRemovalException('No se pudo quitar el fondo.');
    }
    if (cutoutPng == null || cutoutPng.isEmpty) {
      throw BackgroundRemovalException(
        'No se encontró el producto en la foto.',
      );
    }

    final cutout = await _decode(cutoutPng);
    try {
      final box = await _subjectBounds(cutout);
      if (box == null) {
        throw BackgroundRemovalException(
          'No se encontró el producto en la foto.',
        );
      }
      final jpg = await _composeOnWhite(cutout, box);
      final name = '${newId()}.jpg';
      await File(PhotoStorage.instance.resolve(name).path).writeAsBytes(jpg);
      return name;
    } finally {
      cutout.dispose();
    }
  }

  /// Solo el recorte (PNG con fondo transparente) de una foto cualquiera,
  /// o `null` si no se pudo. Lo usa el reconocimiento por foto.
  static Future<Uint8List?> cutoutPng(String absolutePath) async {
    try {
      final result = await _seg.processImage(
        InputImage.fromFilePath(absolutePath),
      );
      final png = result.foregroundBitmap;
      return (png == null || png.isEmpty) ? null : png;
    } catch (_) {
      return null;
    }
  }

  /// El producto (o la foto entera, si no tiene fondo transparente) centrado
  /// en un cuadro blanco de [side] píxeles, en RGBA.
  static Future<Uint8List> squareRgba(Uint8List image, int side) async {
    final codec = await ui.instantiateImageCodec(image, targetWidth: 512);
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      final box =
          await _subjectBounds(img) ??
          ui.Rect.fromLTWH(0, 0, img.width * 1.0, img.height * 1.0);
      final scale =
          side / (math.max(box.width, box.height) * (1 + 2 * _marginRatio));
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
        ..drawImageRect(
          img,
          box,
          ui.Rect.fromCenter(
            center: ui.Offset(side / 2, side / 2),
            width: box.width * scale,
            height: box.height * scale,
          ),
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
      final picture = recorder.endRecording();
      final out = await picture.toImage(side, side);
      picture.dispose();
      final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      out.dispose();
      return data!.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// Rectángulo que contiene los píxeles no transparentes (el producto).
  static Future<ui.Rect?> _subjectBounds(ui.Image img) async {
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final bytes = data.buffer.asUint8List();
    final w = img.width, h = img.height;
    var minX = w, minY = h, maxX = -1, maxY = -1;
    for (var y = 0; y < h; y++) {
      final row = y * w * 4;
      for (var x = 0; x < w; x++) {
        if (bytes[row + x * 4 + 3] > _alphaThreshold) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX < 0) return null;
    // Ignorar "manchitas" sueltas: el producto debe ocupar algo de la foto.
    if ((maxX - minX) < w * 0.05 && (maxY - minY) < h * 0.05) return null;
    return ui.Rect.fromLTRB(
      minX.toDouble(),
      minY.toDouble(),
      maxX + 1.0,
      maxY + 1.0,
    );
  }

  /// Dibuja el producto centrado en un cuadro blanco y lo codifica en JPEG.
  static Future<Uint8List> _composeOnWhite(ui.Image img, ui.Rect box) async {
    final longest = math.max(box.width, box.height);
    final canvasSide = longest * (1 + 2 * _marginRatio);
    final scale = _outputSize / canvasSide;
    final dstW = box.width * scale, dstH = box.height * scale;
    final dst = ui.Rect.fromLTWH(
      (_outputSize - dstW) / 2,
      (_outputSize - dstH) / 2,
      dstW,
      dstH,
    );

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, _outputSize * 1.0, _outputSize * 1.0),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    canvas.drawImageRect(
      img,
      box,
      dst,
      ui.Paint()
        ..filterQuality = ui.FilterQuality.high
        ..isAntiAlias = true,
    );
    final picture = recorder.endRecording();
    final out = await picture.toImage(_outputSize, _outputSize);
    picture.dispose();
    final png = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    if (png == null) throw BackgroundRemovalException('No se pudo guardar.');
    return FlutterImageCompress.compressWithList(
      png.buffer.asUint8List(),
      format: CompressFormat.jpeg,
      quality: 85,
    );
  }
}
