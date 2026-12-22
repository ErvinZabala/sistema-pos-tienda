# Sistema POS Tienda

App Android para una tienda de barrio (Santa Cruz, Bolivia): consulta de precios,
inventario y ventas, pensada para funcionar **sin internet**.

## Funciones (plan)

- Secciones y productos con fotos, presentaciones (unidad, maple…), precio por mayor y venta por kg
- Búsqueda por nombre, escaneo de código de barras y reconocimiento por foto (sin internet)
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
| 5 | Ventas: carrito, cobro, historial y resumen del día (el PIN de ayudantes va con la etapa 6) | ✅ |
| 6 | Sincronización sin internet | ⏳ |
| 7 | Exportar / importar | ⏳ |
| 8 | Reconocimiento por foto completo | ⏳ |
| 9 | Publicación | ⏳ |

> La llave de firma del APK y las claves de Supabase **no** están en este repositorio.
