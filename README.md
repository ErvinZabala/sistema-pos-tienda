<img src="assets/logo.png" width="112" alt="Logo de Mi Tienda">

# Mi Tienda

App Android para una tienda de barrio (Santa Cruz, Bolivia). Lo principal: que
cualquier trabajador sepa **cuánto cuesta** un producto sacándole una foto o
buscándolo por nombre, **sin internet**. También lleva inventario y ventas.

## Descargar

En [la última versión](https://github.com/ErvinZabala/sistema-pos-tienda/releases/latest)
baje el archivo `arm64` (casi todos los celulares). Si no se instala, el `armv7`.

## Funciones

- Cada tienda la personaliza: nombre propio, secciones, íconos y colores
- Secciones y productos con fotos, presentaciones (unidad, maple…), precio por mayor y venta por kg
- Consulta de precios por foto o por nombre: muestra todos los tamaños del producto juntos
- La foto se reconoce dentro del celular, sin internet: letras del envase, forma y color (modelo [MobileNetV3](https://ai.google.dev/edge/mediapipe/solutions/vision/image_embedder) de Google, Apache 2.0)
- Registro rápido: foto, nombre, tamaño y precio (las cantidades son opcionales)
- Códigos de barras: apagados (`kUseBarcodes` en `lib/core/features.dart`)
- Inventario por lotes con vencimientos y alertas
- Calculadora de venta que descuenta stock
- Modo trabajador con PIN
- Registro de movimientos (quién cambió qué)
- Enviar y recibir productos por archivo, sin internet
- Cambiar varios precios a la vez y anotar lo que falta registrar
- Copia de seguridad completa en un archivo
- Cuentas y sincronización con la nube, opcional ([cómo encenderla](NUBE.md))
- Aviso de versión nueva desde GitHub Releases

## Tecnología

Flutter (Dart) · Drift (SQLite) · ML Kit · TensorFlow Lite · Supabase

## Desarrollo

```bash
flutter pub get
dart run build_runner build   # genera el código de la base de datos
flutter run                   # con un celular Android conectado
```

## Etapas

Qué está hecho y qué falta: [hoja de ruta](HOJA_DE_RUTA.md). Cómo probarla:
[casos de prueba](CASOS_DE_PRUEBA.md).

> La llave de firma del APK y las claves de Supabase **no** están en este repositorio.
