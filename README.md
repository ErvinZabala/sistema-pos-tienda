<img src="assets/logo.png" width="112" alt="Logo de Mi Tienda">

# Mi Tienda

App Android para una tienda de barrio (Santa Cruz, Bolivia). Lo principal: que
cualquier trabajador sepa **cuánto cuesta** un producto sacándole una foto o
buscándolo por nombre, **sin internet**. También lleva inventario y ventas.

## Funciones (plan)

- Cada tienda la personaliza: nombre propio, secciones, íconos y colores
- Secciones y productos con fotos, presentaciones (unidad, maple…), precio por mayor y venta por kg
- Consulta de precios por foto o por nombre: muestra todos los tamaños del producto juntos
- La foto se reconoce dentro del celular, sin internet: letras del envase, forma y color (modelo [MobileNetV3](https://ai.google.dev/edge/mediapipe/solutions/vision/image_embedder) de Google, Apache 2.0)
- Registro rápido: foto, nombre, tamaño y precio (las cantidades son opcionales)
- Códigos de barras: apagados (`kUseBarcodes` en `lib/core/features.dart`)
- Inventario por lotes con vencimientos y alertas
- Calculadora de venta que descuenta stock
- Roles: Dueña, Encargado y Ayudante (PIN)
- Registro de movimientos (quién cambió qué)
- Sincronización con la nube cuando hay internet y exportar/importar por archivo cuando no
- Actualizaciones de la app desde GitHub Releases

## Tecnología

Flutter (Dart) · Drift (SQLite) · ML Kit · TensorFlow Lite · Supabase · GitHub Actions

## Desarrollo

```bash
flutter pub get
dart run build_runner build   # genera el código de la base de datos
flutter run                   # con un celular Android conectado
```

## Etapas

| # | Etapa | Estado |
|---|---|---|
| 1 | Secciones, productos, fotos, buscador, escáner, quitar fondo, identificar por foto | ✅ |
| 2 | Prueba de reconocimiento por foto (15–20 productos reales) | 🔔 Pendiente: hacerla cuando haya productos cargados |
| 3 | Registro de movimientos y control | ✅ |
| 4 | Inventario por lotes, vencimientos, alertas y proveedores | ✅ |
| 5 | Ventas: carrito, cobro, historial y resumen del día (el PIN de ayudantes va con la etapa 8) | ✅ |
| 6 | Consulta de precios: tamaños juntos, registro rápido, sin códigos de barras | ✅ |
| 7 | Enviar y recibir productos por archivo, sin internet | ✅ |
| 8 | Usuarios y nube: cada tienda decide cuántas cuentas crear y cuántas son principales | ⏳ |
| 9 | Avisar a la dueña lo no registrado y cambiar varios precios a la vez | ⏳ |
| 10 | Publicación e instalación en los celulares | ⏳ |

> La llave de firma del APK y las claves de Supabase **no** están en este repositorio.
