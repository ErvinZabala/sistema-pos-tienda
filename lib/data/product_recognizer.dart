import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../core/text_utils.dart';
import 'background_remover.dart';
import 'db/database.dart';
import 'photo_storage.dart';
import 'shape_embedder.dart';

/// Huella de una foto: texto leído en el envase, forma y colores.
class Fingerprint {
  Fingerprint(this.histogram, this.ocrText, [this.shape = '']);
  final List<double> histogram;
  final String ocrText;

  /// Ver [ShapeEmbedder].
  final String shape;

  String get histogramText =>
      histogram.map((v) => v.toStringAsFixed(4)).join(',');

  static List<double> parseHistogram(String s) =>
      s.split(',').map((v) => double.tryParse(v) ?? 0).toList();
}

/// Un posible producto con TODOS sus tamaños: en la foto, una botella de 2 L
/// y una de 2,5 L se ven iguales, así que el tamaño lo mira la persona.
class Candidate {
  Candidate(this.items, this.score, {required this.sure});

  /// Del más barato al más caro.
  final List<ProductListItem> items;

  /// Qué tan parecido es (0–1).
  final double score;

  /// Se leyó algo del producto en el envase. Si es false, solo se parece en
  /// la forma o el color, y eso no alcanza para afirmar que es ese.
  final bool sure;
}

/// Reconoce productos por foto **dentro del celular**, gratis y sin internet:
/// 1. Lee el texto del envase (ML Kit Text Recognition).
/// 2. Quita el fondo y compara la forma ([ShapeEmbedder]) y los colores con
///    los de las fotos guardadas.
/// Manda lo que se lee: sin ninguna palabra en común no es ese producto,
/// salvo que la forma sea muy parecida, y entonces avisa que no es seguro.
/// El color solo desempata, o reemplaza a la forma si no se pudo calcular.
/// Nunca decide solo: siempre muestra opciones para que la persona elija.
class ProductRecognizer {
  ProductRecognizer._();

  static TextRecognizer? _ocr;
  static TextRecognizer get _text =>
      _ocr ??= TextRecognizer(script: TextRecognitionScript.latin);

  // ───────────────────────── Huellas ─────────────────────────

  /// Calcula la huella de una foto (ruta absoluta).
  static Future<Fingerprint> fingerprintOf(String absolutePath) async {
    final text = _readText(absolutePath);
    final image =
        await BackgroundRemover.cutoutPng(absolutePath) ??
        await File(absolutePath).readAsBytes();
    return Fingerprint(
      await _histogramOf(image),
      await text,
      await ShapeEmbedder.of(image),
    );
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
  static Future<List<double>> _histogramOf(Uint8List bytes) async {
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
          shape: fp.shape,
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
        shape: fp.shape,
      );

  // ───────────────────────── Comparar ─────────────────────────

  /// Productos más parecidos a la foto [query], de mayor a menor. Cada uno
  /// agrupa sus tamaños.
  static Future<List<Candidate>> rank(
    AppDatabase db,
    Fingerprint query, {
    int limit = 4,
  }) async {
    final families = <String, List<ProductListItem>>{};
    for (final it in await db.allProductItems()) {
      final p = it.product;
      (families[familyKey(p.name, p.brand)] ??= []).add(it);
    }
    if (families.isEmpty) return [];
    final byProduct = <String, List<PhotoFingerprint>>{};
    for (final f in await db.activeFingerprints()) {
      (byProduct[f.productId] ??= []).add(f);
    }

    final names = <String, Set<String>>{};
    final labels = <String, Set<String>>{};
    final colors = <String, double>{};
    final shapes = <String, double>{}; // solo si se pudo comparar
    final queryShape = ShapeEmbedder.decode(query.shape);
    for (final MapEntry(:key, value: items) in families.entries) {
      final p = items.first.product;
      names[key] = _tokens('${p.name} ${p.brand ?? ''}');
      final all = [for (final it in items) ...?byProduct[it.product.id]];
      final hasOwnPhoto = all.any((f) => f.photoPath != null);
      // Las aprendidas al consultar pudieron venir de una elección
      // equivocada: solo valen si en ellas se lee el nombre.
      final prints = [
        for (final f in all)
          if (!hasOwnPhoto ||
              f.photoPath != null ||
              _tokens(f.ocrText)
                  .any((w) => names[key]!.any((n) => _similar(w, n))))
            f,
      ];
      labels[key] = {for (final f in prints) ..._tokens(f.ocrText)};
      colors[key] = prints.fold(
        0,
        (best, f) => math.max(
          best,
          _intersection(
            query.histogram,
            Fingerprint.parseHistogram(f.histogram),
          ),
        ),
      );
      if (queryShape != null) {
        for (final f in prints) {
          final shape = ShapeEmbedder.decode(f.shape);
          if (shape == null) continue;
          shapes[key] = math.max(
            shapes[key] ?? 0,
            ShapeEmbedder.similarity(queryShape, shape),
          );
        }
      }
    }

    /// Parecido a simple vista, para cuando no se leyó nada del producto.
    /// Null: no se parece lo suficiente.
    double? look(String k, {required bool readOther}) {
      final shape = shapes[k];
      if (shape == null) {
        return !readOther && colors[k]! >= minColorOnly ? colors[k] : null;
      }
      return shape >= (readOther ? minShapeReadOther : minShape)
          ? 0.9 * shape + 0.1 * colors[k]!
          : null;
    }

    // Cada palabra leída suma según lo rara que sea: "contenido" o "neto"
    // están en muchos envases; "power", en uno solo. Y vale más si es parte
    // del nombre que si solo aparece en la etiqueta, cuyo aporte tiene tope:
    // mucho texto de relleno no debe ganarle a un nombre leído.
    final byName = {for (final k in families.keys) k: 0.0};
    final byLabel = {for (final k in families.keys) k: 0.0};
    final labelHits = {for (final k in families.keys) k: 0};
    final read = _tokens(query.ocrText);
    for (final word in read) {
      final inName = <String>[], inLabel = <String>[];
      for (final k in families.keys) {
        if (names[k]!.any((n) => _similar(word, n))) {
          inName.add(k);
        } else if (labels[k]!.any((n) => _similar(word, n))) {
          inLabel.add(k);
        }
      }
      final weight =
          math.min(word.length, 6) / 6 / (inName.length + inLabel.length);
      for (final k in inName) {
        byName[k] = byName[k]! + weight;
      }
      for (final k in inLabel) {
        byLabel[k] = byLabel[k]! + 0.4 * weight;
        labelHits[k] = labelHits[k]! + 1;
      }
    }
    final text = {
      for (final k in families.keys)
        k: byName[k]! + math.min(0.35, byLabel[k]!),
    };
    // Prueba de que es ese producto: se lee parte de su nombre, o al menos
    // dos palabras de su etiqueta (una suelta, como "sabor", no dice nada).
    bool sure(String k) => byName[k]! > 0 || labelHits[k]! >= 2;

    final scored = <Candidate>[
      for (final MapEntry(:key, value: items) in families.entries)
        if (sure(key)
                // Con texto, la forma y el color solo desempatan: el mismo
                // producto viene en sabores de distinto color.
                ? 0.8 * math.min(1.0, text[key]!) +
                      0.1 * colors[key]! +
                      0.1 * (shapes[key] ?? colors[key]!)
                : look(key, readOther: read.isNotEmpty)
            case final score?)
          Candidate(
            items..sort(
              (a, b) => a.product.priceCents.compareTo(b.product.priceCents),
            ),
            score,
            sure: sure(key),
          ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    // Si se leyó el nombre de alguno, los que solo se parecen sobran.
    final named = scored.where((c) => c.sure).toList();
    return (named.isEmpty ? scored : named).take(limit).toList();
  }

  /// Parecido de forma mínimo para sugerir algo sin haber leído su nombre.
  /// Medido con 36 fotos en fondo blanco: el mismo producto da de 0,47 a 0,90
  /// y dos distintos, 0,57 o menos en el 99 % de los casos (máximo 0,63).
  static const minShape = 0.60;

  /// Si en el envase se leyó otra cosa, hace falta bastante más.
  static const minShapeReadOther = 0.75;

  /// Parecido de color mínimo, solo si no se pudo comparar la forma.
  static const minColorOnly = 0.65;

  /// Palabras que aparecen en cualquier envase y no identifican a ninguno.
  static const _filler = {
    'para', 'con', 'sin', 'por', 'del', 'los', 'las', 'una', 'que', 'the', //
    'sabor', 'contenido', 'neto', 'producto', 'bolivia', 'industria',
  };

  /// "500", "360ml": un tamaño tampoco dice qué producto es.
  static final _measure = RegExp(r'^\d+(ml|cc|lt|l|g|gr|grs|kg|un)?$');

  static Set<String> _tokens(String text) => normalize(text)
      .split(RegExp(r'[^a-z0-9]+'))
      .where(
        (w) => w.length >= 3 && !_filler.contains(w) && !_measure.hasMatch(w),
      )
      .toSet();

  /// Misma palabra, una empieza con la otra ("power" / "powerade"), o una
  /// sola letra mal leída ("p0wer").
  static bool _similar(String a, String b) {
    if (a == b) return true;
    if (a.length < 4 || b.length < 4) return false;
    if (a.startsWith(b) || b.startsWith(a)) return true;
    if (a.length != b.length || a.length < 5) return false;
    var different = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) different++;
    }
    return different == 1;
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
