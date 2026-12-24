import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'background_remover.dart';

/// Resume el aspecto de un producto (forma y dibujo) con un modelo que corre
/// dentro del celular (ShapeModel.kt). Dos fotos del mismo producto dan
/// resúmenes parecidos aunque no se lea ninguna letra.
class ShapeEmbedder {
  ShapeEmbedder._();
  static const _channel = MethodChannel('mi_tienda/forma');
  static const _side = 224;

  /// Marca de "este celular no pudo": evita recalcularlo en cada consulta.
  static const unavailable = '-';

  /// [image]: el recorte sin fondo o, si no se pudo, la foto entera.
  static Future<String> of(Uint8List image) async {
    try {
      final v = await _channel.invokeListMethod<double>(
        'embed',
        await BackgroundRemover.squareRgba(image, _side),
      );
      return encode(v!);
    } catch (_) {
      return unavailable;
    }
  }

  /// Guarda cada número en un byte: 1024 números en 1,4 KB.
  static String encode(List<double> v) {
    final top = v.fold(0.0, (m, x) => math.max(m, x.abs()));
    if (top == 0) return unavailable;
    return base64Encode(
      Int8List.fromList([for (final x in v) (x / top * 127).round()]).buffer
          .asUint8List(),
    );
  }

  static Int8List? decode(String s) {
    if (s.isEmpty || s == unavailable) return null;
    try {
      return Int8List.sublistView(base64Decode(s));
    } on FormatException {
      return null;
    }
  }

  /// Parecido entre dos resúmenes: 1 = iguales, cerca de 0 = nada que ver.
  static double similarity(Int8List a, Int8List b) {
    if (a.length != b.length) return 0;
    var ab = 0, aa = 0, bb = 0;
    for (var i = 0; i < a.length; i++) {
      ab += a[i] * b[i];
      aa += a[i] * a[i];
      bb += b[i] * b[i];
    }
    return aa == 0 || bb == 0 ? 0 : math.max(0, ab / math.sqrt(aa * bb));
  }
}
