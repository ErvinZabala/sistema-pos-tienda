# Casos de prueba de Mi Tienda

Haga una prueba a la vez, en orden. Si pasa lo que dice **Debe pasar**, ponga
✅. Si no, ponga ❌ y anote el número (por ejemplo "C3") y lo que apareció, mejor
con una captura. Con el número se sabe qué parte está mal.

El menú es el botón de los **tres puntos (⋮)**, arriba a la derecha del inicio.

## Antes de empezar

La app publicada no se instala encima de la que puso Android Studio: hay que
desinstalar esa primero, y **al desinstalar se borra lo que tenía**. Si tiene
productos que quiere conservar:

1. Desde Android Studio instale una vez más la versión nueva (botón ▶).
2. Menú ⋮ → **Copia de seguridad** → **Enviar copia**, y mándesela por WhatsApp.
3. Desinstale la app e instale la publicada.
4. Menú ⋮ → **Copia de seguridad** → **Restaurar una copia** y elija el archivo.

Si no le importa perder lo que hay, desinstale e instale directamente.

## A. Instalar

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| A1 | En el celular abra la página de descargas, baje el archivo `…arm64…apk` y ábralo. Si pide permiso para instalar de esta fuente, acéptelo | Se instala y aparece el ícono "Mi tienda" |
| A2 | Abra la app | Se ve el inicio con secciones, sin quedarse en blanco |
| A3 | Ponga el celular en modo avión y vuelva a abrirla | Funciona igual |

## B. Tienda, secciones y productos

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| B1 | Inicio → "Póngale nombre a su tienda" → escriba el nombre y guarde | El nombre sale arriba en el inicio |
| B2 | Inicio → **Nueva** → cree una sección | Aparece en el inicio. El teclado solo sale al tocar el nombre |
| B3 | Cree "Coca-Cola", tamaño "1 L", Bs 8, con foto | Aparece en su sección con foto y precio |
| B4 | En la ficha de ese producto toque **Agregar otro tamaño**: 2 L, Bs 13, con su foto | La ficha muestra los dos tamaños con sus precios |
| B5 | Cambie el precio del de 2 L a Bs 14 | La ficha muestra 14 y el historial de precios guarda el anterior |
| B6 | Elimine un producto. Luego menú ⋮ → **Papelera** y recupérelo | Desaparece y luego vuelve igual |

## C. ¿Cuánto cuesta? (lo más importante)

Registre antes 15 a 20 productos reales, varios parecidos entre sí.

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| C1 | Busque "coca" | Salen todos los tamaños juntos, cada uno con su precio |
| C2 | Busque mal escrito: "coka" | Igual lo encuentra |
| C3 | **Sacar foto** a un producto registrado | Sale ese producto con sus tamaños |
| C4 | Repita C3 con cada producto, de frente y un poco de lado. Anote cuántos acierta | La mayoría aciertan. Si duda, muestra opciones para elegir |
| C5 | Foto a algo NO registrado, como una escoba | Dice que no lo encontró. **No** debe dar por seguro otro precio |
| C6 | Foto a dos productos parecidos de distinto color | No los confunde, o muestra los dos |
| C7 | Repita C3 en modo avión | Funciona igual |

## D. Cambiar varios precios

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| D1 | Menú ⋮ → **Cambiar precios** → cambie dos precios y guarde | Los dos precios nuevos se ven en sus fichas |
| D2 | Ahí mismo, toque **%** arriba, elija Subir 10 % y **Calcular** | Muestra los precios nuevos, pero no guarda hasta que usted confirme |
| D3 | Cambie un precio y salga sin guardar | Pregunta antes de salir, y el precio queda como estaba |

## E. Lo que no encontraron

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| E1 | Busque algo que no existe, "Sprite" → **Anotar que falta** | El botón cambia a "Anotado para registrarlo" |
| E2 | Vuelva al inicio | Avisa "Falta registrar 1 producto" |
| E3 | Toque el aviso, toque "Sprite", ponga precio y guarde | Se abre con el nombre puesto; al guardar, el aviso desaparece |

## F. Inventario

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| F1 | En una ficha toque **Entrada**: 10 unidades, con costo y vencimiento cercano | El stock dice 10 y el inicio avisa del vencimiento |
| F2 | Toque **Ajustar** y ponga 8 | El stock dice 8 |

## G. Ventas

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| G1 | En la ficha con stock 8, **Agregar a la venta**, ponga 3 y **Cobrar** con Bs 100 en efectivo | Calcula bien el total y el vuelto |
| G2 | Mire la ficha | El stock dice 5 |
| G3 | Menú ⋮ → **Ventas del día** | Está la venta con el total correcto |
| G4 | Abra la venta → **Anular venta** | Queda anulada y el stock vuelve a 8 |

## H. Registro de movimientos

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| H1 | Menú ⋮ → **Registro de movimientos** | Están los cambios que hizo, con fecha y hora |
| H2 | Deshaga un cambio de precio | El producto vuelve al precio anterior |

## I. Modo trabajador con PIN

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| I1 | Menú ⋮ → **Modo trabajador** → elija un PIN y anote el código que muestra | Queda activado |
| I2 | Recorra la app como trabajador | Puede consultar y vender. No hay botones para crear, editar ni borrar, ni se ven costos |
| I3 | Menú ⋮ → **Entrar con PIN**, con un PIN equivocado | Dice que no es el PIN |
| I4 | Entre con el PIN correcto | Vuelven los botones de editar |
| I5 | Salga de la app 5 minutos y vuelva | Está otra vez como trabajador |
| I6 | **Entrar con PIN** → **Olvidé el PIN** → ponga el código anotado | Entra y deja elegir otro PIN |

## J. Pasar productos a otro celular (hacen falta dos)

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| J1 | Celular 1: menú ⋮ → **Enviar productos** → Todo, con fotos → WhatsApp | WhatsApp manda un archivo. Mientras se prepara no deja tocar otra cosa |
| J2 | Celular 2: toque el archivo en WhatsApp | "Mi tienda" aparece entre las opciones para abrirlo |
| J3 | Ábralo | Muestra qué es nuevo y qué cambia de precio **antes** de guardar |
| J4 | Acepte | Los productos aparecen con fotos y precios |
| J5 | Celular 2: saque foto a uno de los recibidos | Lo reconoce |
| J6 | Celular 1: cambie un precio y envíe otra vez. Celular 2: ábralo | Muestra el precio de antes y el nuevo, y deja elegir |

## K. Copia de seguridad

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| K1 | Menú ⋮ → **Copia de seguridad** → **Enviar copia** a usted por WhatsApp | Se manda un archivo y queda la fecha de la última copia |
| K2 | Cree un producto llamado "PRUEBA". Luego **Restaurar una copia** con el archivo de K1 | Muestra qué trae y pregunta. Al aceptar, "PRUEBA" ya no está y lo demás sí, con fotos, stock y ventas |

## L. Aviso de versión nueva

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| L1 | Todavía no se puede probar: sale cuando se publique la siguiente versión | El inicio avisa que hay versión nueva |

## M. Cuentas y nube

Está apagado hasta hacer los pasos de [NUBE.md](NUBE.md). Mientras tanto "Mi
cuenta" no aparece en el menú, y eso está bien.

| N.º | Qué hacer | Debe pasar |
|---|---|---|
| M1 | Celular 1: **Mi cuenta** → crear la tienda | Queda como cuenta Principal |
| M2 | Celular 1: **Cuentas de la tienda** → **Agregar cuenta** → Trabajador | Da un código |
| M3 | Celular 2: **Mi cuenta** → **Me invitaron** → el código | Llegan los productos con fotos. No ve costos ni puede editar |
| M4 | Celular 1: cambie un precio. Espere un minuto con los dos abiertos | El celular 2 muestra el precio nuevo |
| M5 | Los dos en modo avión: venda 2 en uno y 3 en el otro. Quite el modo avión y espere | En los dos el stock baja 5 |
| M6 | Celular 1: quite la cuenta del trabajador | El celular 2 queda con la sesión cerrada |
