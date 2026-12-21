import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../core/text_utils.dart';
import 'background_remover.dart';
import 'db/database.dart';
import 'photo_storage.dart';

/// Huella de una foto: colores del producto + texto leído en el envase.
class Fingerprint {
  Fingerprint(this.histogram, this.ocrText);
  final List<double> histogram;
  final String ocrText;

  String get histogramText =>
      histogram.map((v) => v.toStringAsFixed(4)).join(',');

  static List<double> parseHistogram(String s) =>
      s.split(',').map((v) => double.tryParse(v) ?? 0).toList();
}

/// Un posible producto, con qué tan parecido es (0–1).
class Candidate {
  Candidate(this.item, this.score);
  final ProductListItem item;
  final double score;
  int get percent => (score * 100).round().clamp(1, 99);
}

/// Reconoce productos por foto **dentro del celular**, gratis y sin internet:
/// 1. Lee el texto del envase (ML Kit Text Recognition).
/// 2. Quita el fondo y compara los colores del producto con las fotos
///    guardadas (histograma de color).
/// Junta ambos puntajes y devuelve los productos más parecidos.
/// Nunca decide solo: siempre muestra opciones para que la persona elija.
class ProductRecognizer {
  ProductRecognizer._();

  static TextRecognizer? _ocr;
  static TextRecognizer get _text =>
      _ocr ??= TextRecognizer(script: TextRecognitionScript.latin);

  // ───────────────────────── Huellas ─────────────────────────

  /// Calcula la huella de una foto (ruta absoluta).
  static Future<Fingerprint> fingerprintOf(String absolutePath) async {
    final results = await Future.wait([
      _readText(absolutePath),
      _histogramOf(absolutePath),
    ]);
    return Fingerprint(results[1] as List<double>, results[0] as String);
  }

  static Future<String> _readText(String path) async {
    try {
      final r = await _text.processImage(InputImage.fromFilePath(path));
      return normalize(r.text);
    } catch (_) {
      return '';
    }
  }

  /// Histograma de color del producto, sin el fondo.
  static Future<List<double>> _histogramOf(String path) async {
    final cutout = await BackgroundRemover.cutoutPng(path);
    final bytes = cutout ?? await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final img = frame.image;
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    return _histogramFromRgba(data!.buffer.asUint8List());
  }

  // 12 tonos × 2 saturaciones + 4 grises = 28 casilleros.
  static const _hueBins = 12, _grayBins = 4;
  static const _bins = _hueBins * 2 + _grayBins;

  static List<double> _histogramFromRgba(Uint8List px) {
    final hist = List<double>.filled(_bins, 0);
    var total = 0;
    for (var i = 0; i + 3 < px.length; i += 4) {
      if (px[i + 3] < 128) continue; // transparente: fondo quitado
      final r = px[i] / 255, g = px[i + 1] / 255, b = px[i + 2] / 255;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final v = maxC;
      final s = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
      if (v > 0.92 && s < 0.08) continue; // blanco del fondo
      int bin;
      if (s < 0.18) {
        bin = _hueBins * 2 + math.min(_grayBins - 1, (v * _grayBins).floor());
      } else {
        final d = maxC - minC;
        double h;
        if (maxC == r) {
          h = ((g - b) / d) % 6;
        } else if (maxC == g) {
          h = (b - r) / d + 2;
        } else {
          h = (r - g) / d + 4;
        }
        h = (h * 60 + 360) % 360;
        final hb = math.min(_hueBins - 1, (h / 360 * _hueBins).floor());
        bin = hb * 2 + (s < 0.5 ? 0 : 1);
      }
      hist[bin]++;
      total++;
    }
    if (total == 0) return hist;
    return [for (final c in hist) c / total];
  }

  /// Calcula las huellas de las fotos de productos que aún no la tienen.
  /// [onProgress] recibe (hechas, total).
  static Future<void> ensureFingerprints(
    AppDatabase db, {
    void Function(int done, int total)? onProgress,
  }) async {
    final pending = await db.photosWithoutFingerprint();
    for (var i = 0; i < pending.length; i++) {
      onProgress?.call(i, pending.length);
      final p = pending[i];
      final file = PhotoStorage.instance.resolve(p.photoPath);
      if (!file.existsSync()) continue;
      try {
        final fp = await fingerprintOf(file.path);
        await db.addFingerprint(
          productId: p.productId,
          photoPath: p.photoPath,
          histogram: fp.histogramText,
          ocrText: fp.ocrText,
        );
      } catch (_) {
        // Una foto dañada no debe frenar al resto.
      }
    }
    onProgress?.call(pending.length, pending.length);
  }

  /// "Aprender": guarda la huella de una foto confirmada por el usuario.
  static Future<void> learn(AppDatabase db, String productId, Fingerprint fp) =>
      db.addFingerprint(
        productId: productId,
        histogram: fp.histogramText,
        ocrText: fp.ocrText,
      );

  // ───────────────────────── Comparar ─────────────────────────

  /// Productos más parecidos a la foto [query], de mayor a menor.
  static Future<List<Candidate>> rank(
    AppDatabase db,
    Fingerprint query, {
    int limit = 5,
  }) async {
    final items = await db.allProductItems();
    if (items.isEmpty) return [];
    final prints = await db.activeFingerprints();

    final byProduct = <String, List<PhotoFingerprint>>{};
    for (final f in prints) {
      (byProduct[f.productId] ??= []).add(f);
    }

    final queryTokens = _tokens(query.ocrText);
    final scored = <Candidate>[];
    var anyText = false;
    final textScores = <String, double>{};
    final colorScores = <String, double>{};

    for (final it in items) {
      final id = it.product.id;
      final fps = byProduct[id] ?? const [];

      // Texto: palabras del envase que coinciden con el nombre/marca o con
      // el texto leído en las fotos guardadas del producto.
      final productTokens = <String>{
        ..._tokens(it.product.searchText),
        for (final f in fps) ..._tokens(f.ocrText),
      };
      final t = _textScore(queryTokens, productTokens);
      if (t > 0) anyText = true;
      textScores[id] = t;

      // Color: la foto guardada más parecida.
      var best = 0.0;
      for (final f in fps) {
        best = math.max(
          best,
          _intersection(
            query.histogram,
            Fingerprint.parseHistogram(f.histogram),
          ),
        );
      }
      colorScores[id] = best;
    }

    for (final it in items) {
      final id = it.product.id;
      final t = textScores[id]!, c = colorScores[id]!;
      final score = anyText ? 0.55 * t + 0.45 * c : c;
      if (score >= 0.15) scored.add(Candidate(it, score));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).toList();
  }

  static Set<String> _tokens(String text) =>
      normalize(text)
          .split(RegExp(r'[^a-z0-9]+'))
          .where((w) => w.length >= 3)
          .toSet();

  /// 0–1: cuánto texto del envase coincide. Coincidencias largas pesan más.
  static double _textScore(Set<String> query, Set<String> product) {
    if (query.isEmpty || product.isEmpty) return 0;
    var weight = 0;
    for (final q in query) {
      final hit = product.any(
        (p) =>
            p == q ||
            (q.length >= 4 &&
                p.length >= 4 &&
                (p.startsWith(q) || q.startsWith(p))),
      );
      if (hit) weight += math.min(q.length, 6);
    }
    return math.min(1.0, weight / 8);
  }

  /// Intersección de histogramas: 1 = colores idénticos, 0 = nada en común.
  static double _intersection(List<double> a, List<double> b) {
    if (a.length != b.length) return 0;
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += math.min(a[i], b[i]);
    }
    return s;
  }
}
