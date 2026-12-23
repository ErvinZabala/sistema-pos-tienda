import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/ui/suppliers_screen.dart';

/// Abre las pantallas de inventario en tamaño de celular y con letra grande.
/// Si algo se desborda o falla al dibujarse, la prueba falla.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('número de WhatsApp boliviano', () {
    expect(whatsappNumber('700-00000'), '59170000000');
    expect(whatsappNumber('+591 70000000'), '59170000000');
  });

  testWidgets('entrada, ajuste, alertas y proveedores', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final db = AppDatabase(NativeDatabase.memory());
    late String id;
    await tester.runAsync(() async {
      final section = (await db.allSections()).first.id;
      final supplier = await db.saveSupplier(
        name: 'Distribuidora con un nombre bastante largo',
        phone: '70000000',
        note: 'Pasa los martes y jueves por la mañana',
      );
      id = await db.saveProduct(
        ProductDraft(
          sectionId: section,
          name: 'Huevos',
          priceCents: 100,
          minStock: 50,
          packages: [PackageDraft(name: 'Maple', units: 30, priceCents: 2700)],
        ),
      );
      final t = DateTime.now();
      await db.receiveStock(
        productId: id,
        qty: 30,
        totalCostCents: 2200,
        supplierId: supplier,
        expiresAt: DateTime(t.year, t.month, t.day + 5),
      );
      await db.receiveStock(productId: id, qty: 6);
    });

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await settle();
    expect(find.text('2'), findsOneWidget); // campana: por vencer + queda poco

    router.push('/alerts');
    await settle();
    expect(find.textContaining('Vence en 5 días'), findsOneWidget);
    expect(find.textContaining('Queda poco'), findsOneWidget);

    router.push('/suppliers');
    await settle();
    expect(find.byTooltip('WhatsApp'), findsOneWidget);

    router.push('/product/$id');
    await settle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await settle();
    expect(find.textContaining('Lotes (venda primero'), findsOneWidget);
    expect(find.text('Bs 0,73'), findsOneWidget);

    // Entrada de 2 maples = 60 unidades.
    router.push('/product/$id/stock-in');
    await settle();
    await tester.tap(find.text('Maple (30)'));
    await tester.enterText(find.byType(TextField).first, '2');
    await settle();
    expect(find.textContaining('Son 60 unid.'), findsOneWidget);
    await tester.tap(find.text('Guardar entrada'));
    await settle();
    expect((await tester.runAsync(() => db.productById(id)))!.stock, 96);

    // Salida con motivo.
    router.push('/product/$id/stock-adjust');
    await settle();
    await tester.enterText(find.byType(TextField).first, '6');
    await tester.tap(find.text('Dañado'));
    await settle();
    await tester.tap(find.text('Guardar'));
    await settle();
    expect((await tester.runAsync(() => db.productById(id)))!.stock, 90);

    router.push('/audit');
    await settle();
    expect(find.textContaining('−6 · Dañado'), findsOneWidget);

    // Escanear la caja: muestra primero el precio de la caja.
    final pack = (await tester.runAsync(() => db.watchProductDetail(id).first))!
        .packages
        .single;
    router.push('/product/$id?package=${pack.id}');
    await settle();
    expect(find.text('Maple (30 unid.)'), findsOneWidget);
    expect(find.text('Suelto: Bs 1,00'), findsOneWidget);

    // Formulario con presentaciones abiertas.
    router.push('/product/$id/edit');
    await settle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await settle();
    expect(find.text('Código de la caja o paquete'), findsNothing);

    router.push('/product/new');
    await settle();
    expect(find.text('¿Cuánto hay ahora?'), findsNothing); // opcional
    expect(find.text('Código de barras'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(db.close);
  });
}
