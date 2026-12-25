import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/worker_mode.dart';
import 'package:sistema_pos_tienda/ui/section_form.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late ProviderContainer c;
  late String drinks;
  late String coke;

  ProviderContainer open() =>
      ProviderContainer(overrides: [dbProvider.overrideWithValue(db)]);
  WorkerMode mode() => c.read(workerModeProvider.notifier);
  Future<void> activate() =>
      mode().activate(name: 'Ana', pin: '1234', recoveryCode: '87654321');

  Future<void> prepare() async {
    db = AppDatabase(NativeDatabase.memory());
    c = open();
    drinks = (await db.allSections()).firstWhere((s) => s.name == 'Bebidas').id;
    coke = await db.saveProduct(
      ProductDraft(
        sectionId: drinks,
        name: 'Coca-Cola',
        presentation: '2 L',
        priceCents: 1300,
        stock: 12,
      ),
    );
  }

  final denied = throwsA(isA<DbValidationException>());

  group('PIN', () {
    setUp(prepare);
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    test('sin activar, todo sigue abierto', () async {
      await mode().load();
      expect(c.read(workerModeProvider), Access.open);
      expect(db.actor.canEdit, isTrue);
    });

    test('al volver a abrir la app empieza bloqueada', () async {
      await activate();
      await mode().unlock('1234');
      expect(db.actor.role, 'owner');
      c.dispose();
      db.actor = Actor.owner;
      c = open();
      await mode().load();
      expect(c.read(workerModeProvider), Access.worker);
      expect(db.actor.name, 'Ana');
      expect(db.actor.canEdit, isFalse);
    });

    test('ni el PIN ni el código quedan escritos', () async {
      await activate();
      final saved = await db.getSetting('worker_mode');
      expect(saved, isNot(contains('1234')));
      expect(saved, isNot(contains('87654321')));
    });

    test('con cinco errores hay que esperar, aun reabriendo', () async {
      await activate();
      for (var i = 0; i < WorkerMode.maxTries; i++) {
        await expectLater(mode().unlock('0000'), denied);
      }
      c.dispose();
      c = open();
      await mode().load();
      await expectLater(mode().unlock('1234'), denied);
      expect(c.read(workerModeProvider), Access.worker);
    });

    test('el código entra si se olvidó el PIN', () async {
      await activate();
      await expectLater(mode().recover('11111111'), denied);
      await mode().recover('8765 4321');
      expect(c.read(workerModeProvider), Access.unlocked);
    });

    test('un trabajador no puede quitar ni cambiar el PIN', () async {
      await activate();
      await expectLater(mode().deactivate(), denied);
      await expectLater(activate(), denied);
      await mode().unlock('1234');
      await mode().deactivate();
      expect(c.read(workerModeProvider), Access.open);
      expect(await db.getSetting('worker_mode'), isNull);
    });

    test('se bloquea sola a los 5 minutos fuera, no antes', () async {
      await activate();
      await mode().unlock('1234');
      final t = DateTime(2026, 1, 1, 10);
      mode().left(t);
      expect(mode().cameBack(t.add(const Duration(minutes: 4))), isFalse);
      expect(c.read(canEditProvider), isTrue);
      mode().left(t);
      expect(mode().cameBack(t.add(const Duration(minutes: 5))), isTrue);
      expect(c.read(canEditProvider), isFalse);
    });

    test('el trabajador vende, pero la base no le deja cambiar nada', () async {
      await activate();
      final p = (await db.productById(coke))!;
      final sale = await db.recordSale(
        lines: [SaleLine(product: p, qty: 1)],
        payment: PaymentMethod.cash,
      );
      expect((await db.productById(coke))!.stock, 11);
      final entry = (await db.select(db.auditEntries).get()).first;
      final lot = (await db.select(db.stockLots).get()).first;
      for (final change in <Future<void> Function()>[
        () => db.saveProduct(
          ProductDraft(
            id: coke,
            sectionId: drinks,
            name: 'Coca-Cola',
            priceCents: 1,
          ),
        ),
        () => db.deleteProduct(coke),
        () => db.restoreProduct(coke),
        () => db.saveSection(name: 'X', icon: 'home', color: 1),
        () => db.deleteSection(drinks),
        () => db.restoreSection(drinks),
        () => db.reorderSections([drinks]),
        () => db.receiveStock(productId: coke, qty: 1),
        () => db.removeStock(productId: coke, qty: 1, reason: 'x'),
        () => db.setCountedStock(coke, 11),
        () => db.setLotExpiry(lot.id, DateTime(2030)),
        () => db.saveSupplier(name: 'X'),
        () => db.deleteSupplier('x'),
        () => db.voidSale(sale),
        () => db.revert(entry),
        () async => db.checkStoreName('X'),
      ]) {
        await expectLater(change(), denied);
      }
      final after = (await db.productById(coke))!;
      expect((after.priceCents, after.stock), (1300, 11));
    });
  });

  group('pantallas', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> start(WidgetTester t) async {
      t.view.physicalSize = const Size(780, 1690);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        await initializeDateFormatting('es');
        await prepare();
      });
      router.go('/');
      await t.pumpWidget(
        UncontrolledProviderScope(container: c, child: const App()),
      );
      await settle(t);
    }

    Future<void> finish(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      c.dispose();
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(db.close);
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.tap(f);
      await settle(t);
    }

    Future<void> pin(WidgetTester t, String digits) async {
      for (final d in digits.split('')) {
        await t.tap(find.text(d));
        await t.pump();
      }
      await settle(t);
    }

    testWidgets('activar, quedar bloqueado y entrar con el PIN', (t) async {
      await start(t);
      await tap(t, find.byIcon(Icons.more_vert));
      await t.ensureVisible(find.text('Modo trabajador'));
      await t.pump();
      await tap(t, find.text('Modo trabajador'));
      await tap(t, find.text('Elegir PIN'));
      await pin(t, '1234');
      await pin(t, '9999');
      expect(find.text('No coinciden. Elija el PIN otra vez.'), findsOneWidget);
      await pin(t, '1234');
      await pin(t, '1234');
      expect(find.text('Anote este código'), findsOneWidget);
      await tap(t, find.text('Ya lo anoté: activar'));
      expect(c.read(workerModeProvider), Access.worker);

      await tap(t, find.byIcon(Icons.more_vert));
      expect(find.text('Papelera'), findsNothing);
      await tap(t, find.text('Entrar con PIN'));
      await pin(t, '0000');
      expect(find.text('Ese no es el PIN.'), findsOneWidget);
      await pin(t, '1234');
      expect(c.read(workerModeProvider), Access.unlocked);
      expect(find.text('Papelera'), findsOneWidget);
      await finish(t);
    });

    testWidgets('el trabajador ve el precio, pero no cómo cambiarlo', (
      t,
    ) async {
      await start(t);
      await t.runAsync(activate);
      router.push('/product/$coke');
      await settle(t);
      expect(find.text('Bs 13,00'), findsWidgets);
      expect(find.text('Agregar a la venta'), findsOneWidget);
      for (final hidden in ['Entrada', 'Ajustar', 'Agregar otro tamaño']) {
        expect(find.text(hidden), findsNothing);
      }
      expect(find.byTooltip('Editar'), findsNothing);
      await tap(t, find.byTooltip('Cambiar con PIN'));
      await pin(t, '1234');
      expect(find.byTooltip('Editar'), findsOneWidget);
      await finish(t);
    });

    testWidgets('ninguna pantalla de cambios se abre sin PIN', (t) async {
      await start(t);
      await t.runAsync(activate);
      for (final path in [
        '/product/new',
        '/product/$coke/edit',
        '/product/$coke/stock-in',
        '/product/$coke/stock-adjust',
        '/audit',
        '/sales',
        '/sales/x',
        '/suppliers',
        '/customize',
        '/send',
        '/receive',
        '/trash',
        '/worker',
      ]) {
        router.go(path);
        await settle(t);
        expect(router.state.uri.path, '/', reason: path);
      }
      await finish(t);
    });

    testWidgets('al bloquearse sola cierra el formulario abierto', (t) async {
      await start(t);
      await t.runAsync(activate);
      await settle(t);
      await t.runAsync(() => mode().unlock('1234'));
      await settle(t);
      await t.longPress(find.text('Abarrotes'));
      await settle(t);
      expect(find.byType(SectionFormScreen), findsOneWidget);
      mode().left(DateTime.now().subtract(const Duration(minutes: 6)));
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await settle(t);
      expect(find.byType(SectionFormScreen), findsNothing);
      expect(c.read(canEditProvider), isFalse);
      await finish(t);
    });
  });
}
