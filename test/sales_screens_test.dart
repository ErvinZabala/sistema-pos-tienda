import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/providers.dart';

/// Una venta completa en tamaño de celular y con letra grande.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  testWidgets('buscar, cobrar, ver y anular una venta', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final db = AppDatabase(NativeDatabase.memory());
    late String beer, rice;
    await tester.runAsync(() async {
      final section = (await db.allSections()).first.id;
      beer = await db.saveProduct(
        ProductDraft(
          sectionId: section,
          name: 'Cerveza en lata de 350 ml',
          priceCents: 1000,
          stock: 30,
          packages: const [
            PackageDraft(name: 'Caja', units: 24, priceCents: 21600),
          ],
        ),
      );
      rice = await db.saveProduct(
        ProductDraft(
          sectionId: section,
          name: 'Arroz',
          priceCents: 800,
          saleUnit: SaleUnit.kg,
          stock: 1,
        ),
      );
    });

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await settle();
    }

    Future<double> stock(String id) async =>
        (await tester.runAsync(() => db.productById(id)))!.stock;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await settle();
    await tap(find.byTooltip('Vender'));

    // Una caja de cerveza.
    await tap(find.text('Buscar'));
    await tester.enterText(find.byType(TextField), 'cerveza');
    await settle();
    await tap(find.text('Cerveza en lata de 350 ml'));
    await tap(find.text('Caja (24)'));
    expect(find.textContaining('· Caja'), findsOneWidget);

    // 1,5 kg de arroz: hay 1 kg, avisa pero deja vender.
    await tap(find.text('Buscar'));
    await tester.enterText(find.byType(TextField), 'arroz');
    await settle();
    await tap(find.text('Arroz'));
    for (final k in ['1', ',', '5']) {
      await tap(find.widgetWithText(FilledButton, k));
    }
    await tap(find.text('Aceptar'));
    expect(find.text('Bs 228,00'), findsOneWidget);
    expect(find.textContaining('En stock figura 1'), findsOneWidget);

    // Paga con 300.
    await tap(find.text('Cobrar'));
    for (final k in ['3', '0', '0']) {
      await tap(find.widgetWithText(FilledButton, k));
    }
    // El cambio se ve sin tener que bajar la pantalla.
    expect(find.text('Bs 72,00').hitTestable(), findsOneWidget);
    await tap(find.text('Registrar venta'));
    expect(find.text('Bs 72,00'), findsOneWidget);
    expect(await stock(beer), 6);
    expect(await stock(rice), 0);

    await tap(find.text('Ir al inicio'));
    expect(find.byTooltip('Vender'), findsOneWidget); // carrito vacío

    router.push('/sales');
    await settle();
    expect(find.text('1 venta'), findsOneWidget);
    await tap(find.textContaining('Cerveza en lata'));
    expect(find.textContaining('cambio Bs 72,00'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await settle();
    await tap(find.text('Anular venta'));
    await tap(find.text('Anular'));
    expect(find.text('Anulada por Dueña'), findsOneWidget);
    expect(await stock(beer), 30);
    expect(await stock(rice), 1);

    router.push('/product/$beer');
    await settle();
    expect(find.text('Agregar a la venta'), findsOneWidget);
    router.push('/audit');
    await settle();
    expect(find.textContaining('Venta anulada:'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(db.close);
  });
}
