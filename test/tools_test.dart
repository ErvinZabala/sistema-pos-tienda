import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/backup.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/photo_storage.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/update_check.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final denied = throwsA(isA<DbValidationException>());
  const helper = Actor(id: 'h', name: 'Ana', role: 'helper');

  Future<String> add(AppDatabase db, String name, int cents, {double q = 0}) =>
      db.allSections().then(
        (s) => db.saveProduct(
          ProductDraft(
            sectionId: s.first.id,
            name: name,
            priceCents: cents,
            stock: q,
          ),
        ),
      );

  group('precios', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('subir y bajar redondea a 10 centavos', () {
      expect(adjustPrice(850, percent: 10), 940);
      expect(adjustPrice(1000, percent: -5), 950);
      expect(adjustPrice(850, addCents: 50), 900);
      expect(adjustPrice(100, addCents: -500), 10);
    });

    test('cambia solo los distintos y lo deja en el registro', () async {
      final a = await add(db, 'Arroz', 800, q: 5);
      final b = await add(db, 'Azúcar', 700);
      expect(await db.changePrices({a: 900, b: 700}), 1);
      final p = (await db.productById(a))!;
      expect((p.priceCents, p.stock), (900, 5));
      final e = (await db.watchAudit(actions: {AuditAction.priceChanged}).first)
          .single;
      expect(e.targetName, 'Arroz');
      await db.revert(e);
      expect((await db.productById(a))!.priceCents, 800);
    });

    test('todo o nada, y nunca un trabajador', () async {
      final a = await add(db, 'Arroz', 800);
      await expectLater(db.changePrices({a: 900, 'x': 500}), denied);
      await expectLater(db.changePrices({a: 0}), denied);
      db.actor = helper;
      await expectLater(db.changePrices({a: 900}), denied);
      expect((await db.productById(a))!.priceCents, 800);
    });

    test('un trabajador anota lo que falta una sola vez', () async {
      db.actor = helper;
      await db.reportMissing(query: 'Fanta 2 L');
      await db.reportMissing(query: ' fanta 2 l ');
      final m = (await db.watchMissed().first).single;
      expect((m.query, m.actorName), ('Fanta 2 L', 'Ana'));
      await expectLater(db.closeMissed(m.id), denied);
      db.actor = Actor.owner;
      await db.closeMissed(m.id);
      expect(await db.watchMissed().first, isEmpty);
    });
  });

  group('copia de seguridad', () {
    late Directory tmp, photosA, photosB;
    late AppDatabase a, b;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('copia_test');
      photosA = Directory('${tmp.path}/a')..createSync();
      photosB = Directory('${tmp.path}/b')..createSync();
      a = AppDatabase(NativeDatabase.memory());
      b = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() async {
      await a.close();
      await b.close();
      tmp.deleteSync(recursive: true);
    });
    String zip() => '${tmp.path}/copia.zip';

    Future<String> fill() async {
      File('${photosA.path}/foto-1.jpg').writeAsBytesSync([1, 2, 3]);
      final id = await a.saveProduct(
        ProductDraft(
          sectionId: (await a.allSections()).first.id,
          name: 'Arroz',
          priceCents: 800,
          stock: 10,
          photoPaths: ['foto-1.jpg'],
        ),
      );
      await a.recordSale(
        lines: [SaleLine(product: (await a.productById(id))!, qty: 3)],
        payment: PaymentMethod.cash,
      );
      await a.saveSetting(AppDatabase.storeNameKey, 'Doña Rosa');
      await a.saveSetting('worker_mode', 'secreto-del-celular');
      return id;
    }

    Future<void> restore() =>
        Backup.restore(b, zip(), photosDir: photosB.path, tempDir: tmp.path);

    test('todo vuelve igual en otro celular', () async {
      final id = await fill();
      await Backup.create(a, zip(), photosDir: photosA.path);
      final info = await Backup.read(zip());
      expect((info.storeName, info.products, info.sales), ('Doña Rosa', 1, 1));
      await add(b, 'Lo que había', 100, q: 1);
      await b.saveSetting('worker_mode', 'el de este');
      final seen = expectLater(
        b.watchProductDetail(id),
        emitsThrough(isNotNull),
      );
      await restore();
      await seen; // las pantallas abiertas se enteran
      expect(
        [for (final p in await b.allProductItems()) p.product.name],
        ['Arroz'],
      );
      expect((await b.productById(id))!.stock, 7);
      expect((await b.watchSalesDay(DateTime.now()).first).totalCents, 2400);
      expect(await b.getSetting('store_name'), 'Doña Rosa');
      expect(await b.getSetting('worker_mode'), 'el de este');
      expect(File('${photosB.path}/foto-1.jpg').readAsBytesSync(), [1, 2, 3]);
      // Y se puede seguir trabajando.
      await b.voidSale(
        (await b.watchSalesDay(DateTime.now()).first).sales.first.sale.id,
      );
      expect((await b.productById(id))!.stock, 10);
    });

    test('la copia no lleva el PIN ni deja archivos sueltos', () async {
      await fill();
      await Backup.create(a, zip(), photosDir: photosA.path);
      final db = File('${tmp.path}/x.sqlite');
      expect(tmp.listSync().whereType<File>(), hasLength(1));
      await a.customStatement('VACUUM INTO ?', [db.path]);
      expect(
        String.fromCharCodes(db.readAsBytesSync()),
        contains('secreto-del-celular'),
      );
      await restore();
      expect(await b.getSetting('worker_mode'), isNull);
      expect(await Backup.isBackup(zip()), isTrue);
    });

    test('un archivo dañado no cambia nada', () async {
      await add(b, 'Lo que había', 100);
      File(zip()).writeAsStringSync('no soy un zip');
      expect(await Backup.isBackup(zip()), isFalse);
      await expectLater(restore(), denied);
      await fill();
      await Backup.create(a, zip(), photosDir: photosA.path);
      final bytes = File(zip()).readAsBytesSync();
      File(zip()).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      await expectLater(restore(), denied);
      expect((await b.allProductItems()).single.product.name, 'Lo que había');
    });

    test('un trabajador no puede', () async {
      await fill();
      await Backup.create(a, zip(), photosDir: photosA.path);
      a.actor = b.actor = helper;
      await expectLater(
        Backup.create(a, zip(), photosDir: photosA.path),
        denied,
      );
      await expectLater(restore(), denied);
    });
  });

  group('versión nueva', () {
    test('la versión del código es la de pubspec', () {
      final line = File('pubspec.yaml')
          .readAsLinesSync()
          .firstWhere((l) => l.startsWith('version:'));
      expect(line, startsWith('version: $kAppVersion+'));
    });

    test('compara números, no letras', () {
      expect(isNewer('1.10.0', '1.9.2'), isTrue);
      expect(isNewer('1.1.0', '1.1.0'), isFalse);
      expect(isNewer('1.0.9', '1.1.0'), isFalse);
    });

    test('pregunta cada 12 horas y recuerda la respuesta', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final c = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
      var asked = 0;
      Future<String?> latest() async {
        asked++;
        return '99.0.0';
      }

      final n = c.read(updateProvider.notifier);
      final t = DateTime(2026, 1, 1, 8);
      await n.check(latest: () async => null, now: t);
      expect(c.read(updateProvider), isNull);
      await n.check(latest: latest, now: t);
      await n.check(latest: latest, now: t.add(const Duration(hours: 2)));
      expect(asked, 1);
      expect(c.read(updateProvider)!.version, '99.0.0');
      await n.check(latest: latest, now: t.add(const Duration(hours: 13)));
      expect(asked, 2);
      c.dispose();
      await db.close();
    });
  });

  testWidgets('cambiar varios precios y registrar lo que faltaba', (t) async {
    t.view.physicalSize = const Size(780, 1690);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    late AppDatabase db;
    late String rice;
    await t.runAsync(() async {
      await initializeDateFormatting('es');
      PhotoStorage.initAt(Directory.systemTemp);
      db = AppDatabase(NativeDatabase.memory());
      rice = await add(db, 'Arroz', 800);
      await add(db, 'Azúcar', 700);
    });
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await t.tap(f);
      await settle();
    }

    router.go('/');
    await t.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await settle();
    await tap(find.byTooltip('Más opciones'));
    await tap(find.text('Cambiar precios'));
    await tap(find.byTooltip('Subir o bajar todos'));
    await tap(find.text('%'));
    await t.enterText(find.widgetWithText(TextField, 'Porcentaje'), '10');
    await tap(find.text('Calcular'));
    expect(find.text('Antes: Bs 8,00'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, '7,70'), '7,00');
    await settle();
    await tap(find.text('Guardar 1 precio'));
    await t.runAsync(() async {
      expect((await db.productById(rice))!.priceCents, 880);
    });

    await t.pump(const Duration(seconds: 5)); // se va el aviso
    router.go('/search');
    await settle();
    await t.enterText(find.byType(TextField), 'Fanta');
    await settle();
    await tap(find.text('Anotar que falta'));
    expect(find.text('Anotado para registrarlo'), findsOneWidget);
    router.go('/');
    await settle();
    await tap(find.text('Falta registrar 1 producto'));
    await tap(find.text('Fanta'));
    expect(find.widgetWithText(TextFormField, 'Fanta'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextFormField, 'Precio de venta *'),
      '9',
    );
    await tap(find.text('Guardar').last);
    await t.runAsync(() async {
      expect(await db.watchMissed().first, isEmpty);
      expect(await db.allProductItems(), hasLength(3));
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    await t.runAsync(db.close);
  });
}
