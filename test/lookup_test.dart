import 'dart:io';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/product_recognizer.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/shape_embedder.dart';
import 'package:sistema_pos_tienda/ui/identify_screen.dart';

/// Consultar precios: tamaños juntos, reconocer por foto y registro rápido.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  late AppDatabase db;
  late String section;

  Future<String> add(
    String name,
    String? size,
    int price, {
    double stock = 0,
  }) => db.saveProduct(
    ProductDraft(
      sectionId: section,
      name: name,
      presentation: size,
      priceCents: price,
      stock: stock,
    ),
  );

  // Color puro en un casillero del histograma.
  List<double> color(int bin) => List.generate(28, (i) => i == bin ? 1.0 : 0.0);
  const red = 1, blue = 15;

  Future<void> photo(String id, int bin, String text) => db.addFingerprint(
    productId: id,
    histogram: Fingerprint(color(bin), '').histogramText,
    ocrText: text,
  );

  Future<List<String>> names(int bin, String text) async => [
    for (final c in await ProductRecognizer.rank(
      db,
      Fingerprint(color(bin), text),
    ))
      c.items.first.product.name,
  ];

  group('datos', () {
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      section = (await db.allSections()).first.id;
    });
    tearDown(() => db.close());

    test('la foto de un tamaño muestra todos, por precio', () async {
      await add('Coca-Cola', '3 L', 1700);
      final two = await add('Coca-Cola', '2 L', 1300);
      await add('coca-cola ', '1 L', 800);
      await photo(two, red, 'coca cola sabor original');
      final r = await ProductRecognizer.rank(
        db,
        Fingerprint(color(red), 'coca cola'),
      );
      expect(r.single.items.map((i) => i.product.presentation), [
        '1 L',
        '2 L',
        '3 L',
      ]);
    });

    test('otro sabor se reconoce por la marca, no por el color', () async {
      final power = await add('Power', '500 ml', 800);
      final soda = await add('Fanta', '500 ml', 700);
      await photo(power, blue, 'power bebida isotonica contenido neto');
      await photo(soda, red, 'fanta bebida gaseosa contenido neto');
      // Power rojo: el color es el de la Fanta.
      expect((await names(red, 'power bebida contenido neto')).first, 'Power');
      expect((await names(red, 'p0wer')).first, 'Power');
    });

    test('las palabras comunes no hacen ganar a un producto', () async {
      final milk = await add('Leche', '1 L', 800);
      final oil = await add('Aceite Fino', '1 L', 1500);
      await photo(milk, blue, 'industria boliviana contenido neto vence');
      await photo(oil, red, 'fino');
      expect(
        (await names(blue, 'industria boliviana contenido neto fino')).first,
        'Aceite Fino',
      );
    });

    test('algo que no está registrado no se parece a nada', () async {
      final power = await add('Power', '1 L', 800);
      await photo(power, blue, 'power ade sabor multifrutas hidratacion 500ml');
      // Mezcla con un 40 % del color del Power, sin letras (una escoba).
      final broom = List<double>.filled(28, 0)
        ..[blue] = 0.4
        ..[red] = 0.6;
      expect(await ProductRecognizer.rank(db, Fingerprint(broom, '')), isEmpty);
      // Mismo color, pero en el envase dice otra cosa.
      expect(await names(blue, 'virutex escoba suave'), isEmpty);
      // Palabras y medidas que trae cualquier envase.
      expect(await names(blue, 'escoba sabor contenido neto 500ml'), isEmpty);
      // Una sola palabra suelta de la etiqueta no alcanza; dos sí.
      expect(await names(red, 'multifrutas'), isEmpty);
      expect(await names(red, 'multifrutas hidratacion'), ['Power']);
    });

    test('solo por color sugiere, pero avisa que no es seguro', () async {
      final power = await add('Power', '1 L', 800);
      await photo(power, blue, 'power');
      final byColor = await ProductRecognizer.rank(
        db,
        Fingerprint(color(blue), ''),
      );
      expect(byColor.single.sure, isFalse);
      final byName = await ProductRecognizer.rank(
        db,
        Fingerprint(color(red), 'power'),
      );
      expect(byName.single.sure, isTrue);
    });

    test('una elección equivocada anterior no confunde', () async {
      final power = await add('Power', '1 L', 800);
      await db.addFingerprint(
        productId: power,
        photoPath: 'power.jpg',
        histogram: Fingerprint(color(blue), '').histogramText,
        ocrText: 'power ade',
      );
      await db
          .into(db.productPhotos)
          .insert(
            ProductPhotosCompanion.insert(
              id: newId(),
              productId: power,
              localPath: 'power.jpg',
            ),
          );
      // Antes tocaron Power con la foto de una escoba roja.
      await photo(power, red, 'virutex escoba suave');
      expect(await names(red, ''), isEmpty);
      expect(await names(red, 'virutex escoba suave'), isEmpty);
      expect(await names(red, 'power'), ['Power']);
    });

    test('sin letras reconoce por la forma', () async {
      // Vectores con un parecido conocido entre sí.
      String shape(double like) => ShapeEmbedder.encode([
        like,
        math.sqrt(1 - like * like),
        for (var i = 0; i < 1022; i++) 0,
      ]);
      Future<List<Candidate>> see(double like, String text, {int bin = red}) =>
          ProductRecognizer.rank(
            db,
            Fingerprint(color(bin), text, shape(like)),
          );
      final broom = await db.saveProduct(
        ProductDraft(
          sectionId: section,
          name: 'Escoba',
          priceCents: 2500,
          photoPaths: const ['escoba.jpg'],
        ),
      );
      await db.addFingerprint(
        productId: broom,
        photoPath: 'escoba.jpg',
        histogram: Fingerprint(color(red), '').histogramText,
        ocrText: '',
        shape: shape(1),
      );

      final r = await see(0.7, '');
      expect(r.single.items.first.product.name, 'Escoba');
      expect(r.single.sure, isFalse);
      // Otra forma: no, aunque el color sea idéntico.
      expect(await see(0.5, ''), isEmpty);
      // Dice otra marca: tiene que ser casi igual.
      expect(await see(0.7, 'virutex'), isEmpty);
      expect(await see(0.85, 'virutex'), hasLength(1));

      // Si se lee el nombre de otro, ese manda.
      await add('Power', '1 L', 800);
      final named = await see(0.95, 'power');
      expect(named.single.items.first.product.name, 'Power');
      expect(named.single.sure, isTrue);
    });

    test('las fotos de antes se vuelven a analizar para tener forma', () async {
      final id = await db.saveProduct(
        ProductDraft(
          sectionId: section,
          name: 'Balde',
          priceCents: 3000,
          photoPaths: const ['balde.jpg'],
        ),
      );
      Future<void> save(String shape) => db.addFingerprint(
        productId: id,
        photoPath: 'balde.jpg',
        histogram: Fingerprint(color(red), '').histogramText,
        ocrText: '',
        shape: shape,
      );
      await save('');
      expect(await db.photosWithoutFingerprint(), hasLength(1));
      // En un celular que no puede, no se repite para siempre.
      await save(ShapeEmbedder.unavailable);
      expect(await db.photosWithoutFingerprint(), isEmpty);
      expect(await db.activeFingerprints(), hasLength(1));
    });

    test('solo con precio no está agotado ni avisa', () async {
      final a = await add('Pan', null, 100);
      final b = await add('Arroz', '1 kg', 900, stock: 2);
      expect((await db.productById(a))!.tracksStock, isFalse);
      expect((await db.productById(b))!.tracksStock, isTrue);
      await db.setCountedStock(b, 0);
      final alerts = await db.watchAlerts().first;
      expect(alerts.out.map((p) => p.id), [b]);
    });

    test('el tamaño queda en el nombre de la venta', () async {
      final id = await add('Coca-Cola', '2 L', 1300);
      expect((await db.productById(id))!.fullName, 'Coca-Cola 2 L');
      expect(
        (await db.watchAudit().first).any(
          (e) => e.targetName == 'Coca-Cola 2 L',
        ),
        isTrue,
      );
    });
  });

  testWidgets('inicio, tamaños juntos y agregar otro tamaño', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    db = AppDatabase(NativeDatabase.memory());
    late String one;
    await tester.runAsync(() async {
      section = (await db.allSections()).first.id;
      one = await add('Coca-Cola', '1 L', 800);
      await add('Coca-Cola', '2,5 L retornable', 123450);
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
      await tester.ensureVisible(f);
      await settle();
      await tester.tap(f);
      await settle();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await settle();
    expect(find.text('¿Cuánto cuesta?'), findsOneWidget);
    expect(find.text('Sacar foto'), findsOneWidget);
    // Ponerle nombre a la tienda.
    expect(find.text('Mi Tienda'), findsOneWidget);
    await tap(find.text('Póngale nombre a su tienda'));
    await tap(find.text('Guardar'));
    expect(find.text('Escriba el nombre de la tienda'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Tienda Doña Rosa');
    await tap(find.text('Guardar'));
    expect(find.text('Tienda Doña Rosa'), findsOneWidget);
    expect(find.text('Póngale nombre a su tienda'), findsNothing);
    expect(find.byIcon(Icons.qr_code_scanner), findsNothing);

    await tap(find.text('Buscar por nombre'));
    await tester.enterText(find.byType(TextField), 'coca');
    await settle();
    expect(find.textContaining('Agotado'), findsNothing);
    expect(find.textContaining('1 L'), findsOneWidget);

    router.push('/product/$one');
    await settle();
    await tap(find.text('Agregar otro tamaño'));
    expect(find.text('Coca-Cola'), findsWidgets);

    // Mismo tamaño: avisa antes de duplicar.
    Finder field(String label) => find.widgetWithText(TextFormField, label);
    await tester.enterText(field('Tamaño'), '1 l');
    await tester.enterText(field('Precio de venta *'), '17');
    await tap(find.textContaining('Guardar').last);
    expect(find.text('Ya está registrado'), findsOneWidget);
    await tap(find.text('Corregir'));
    await tester.enterText(field('Tamaño'), '3 L');
    await tap(find.textContaining('Guardar').last);

    final family = (await tester.runAsync(
      () => db.watchFamily('Coca-Cola', null).first,
    ))!;
    expect(family.map((p) => p.presentation), [
      '1 L',
      '3 L',
      '2,5 L retornable',
    ]);
    expect(find.text('Todos los tamaños'), findsOneWidget);

    // Tarjeta de resultado de la foto, en pantalla chica y letra grande.
    final items = (await tester.runAsync(db.allProductItems))!;
    Product? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              FamilyCard(items: items, best: true, onTap: (p) => chosen = p),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Lo más parecido'), findsOneWidget);
    await tester.tap(find.text('1 L'));
    expect(chosen?.id, one);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(db.close);
  });

  testWidgets('abre el archivo que llega de WhatsApp', (tester) async {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    final tmp = Directory.systemTemp.createTempSync('abrir');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final other = File('${tmp.path}/otro.zip')..writeAsBytesSync([1, 2, 3]);
    const channel = MethodChannel('mi_tienda/archivo');
    String? pending = other.path;
    router.go('/'); // la prueba anterior pudo dejar otra pantalla
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      c,
    ) async {
      final path = pending;
      pending = null;
      return path;
    });
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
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
    // Se abrió con un .zip que no es de la app: lo dice y no guarda nada.
    expect(find.text('Recibir productos'), findsOneWidget);
    expect(
      find.textContaining('Ese archivo no es de esta app'),
      findsOneWidget,
    );
    router.pop();
    await settle();
    expect(find.text('Sacar foto'), findsOneWidget);

    // Llega otro con la app ya abierta.
    pending = other.path;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('arrived')),
      (_) {},
    );
    await settle();
    expect(find.text('Recibir productos'), findsOneWidget);
    router.go('/');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
