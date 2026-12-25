# Encender las cuentas y la nube

Sirve para que los celulares de la tienda se actualicen solos cuando hay
internet. Es opcional: sin esto la app funciona completa en cada celular.

1. Entre a [supabase.com](https://supabase.com) y cree una cuenta gratis.
2. **New project**: nombre "mi-tienda", región **South America (São Paulo)**. La
   contraseña de la base guárdela usted; la app no la usa.
3. Menú izquierdo → **SQL Editor** → pegue todo el contenido de
   [supabase/mi_tienda.sql](supabase/mi_tienda.sql) → **Run**. Debe decir
   *Success*.
4. **Authentication** → **Sign In / Providers** → **Email** → apague
   **Confirm email** → **Save**.
5. **Project Settings** → **API Keys**: copie la clave **publishable**
   (`sb_publishable_…`). En **Data API** copie la **URL** (`https://….supabase.co`).
6. Esos dos datos van en `lib/core/cloud_config.dart` y se arma una versión nueva.

> La clave **secret** (`sb_secret_…`) y las contraseñas no se comparten con
> nadie ni van en este repositorio.

El plan gratis pausa el proyecto tras varios días sin uso: se reactiva desde su
página. Los celulares siguen funcionando mientras tanto.

## Probar sin crear el proyecto (para programar)

```bash
cd tool/nube_prueba && npm install && node servidor.mjs
flutter test --dart-define=NUBE=1 test/cloud_sync_test.dart   # en otra terminal
```
