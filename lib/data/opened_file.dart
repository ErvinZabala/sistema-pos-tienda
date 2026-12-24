import 'package:flutter/services.dart';

/// Archivo de productos abierto con la app desde WhatsApp, Quick Share u otra
/// (lo entrega MainActivity.kt).
class OpenedFile {
  OpenedFile._();
  static const _channel = MethodChannel('mi_tienda/archivo');

  /// Llama a [onFile] con el archivo con el que se abrió la app, si hubo, y
  /// con cada uno que llegue después. [onError]: no se pudo leer.
  static Future<void> listen({
    required void Function(String path) onFile,
    required void Function() onError,
  }) async {
    Future<void> take() async {
      try {
        final path = await _channel.invokeMethod<String>('take');
        if (path != null) onFile(path);
      } on MissingPluginException {
        // En las pruebas no hay Android.
      } on PlatformException {
        onError();
      }
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived') await take();
    });
    await take();
  }
}
