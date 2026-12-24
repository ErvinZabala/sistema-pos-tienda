import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/core/theme.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/photo_storage.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/transfer_file.dart';
import 'package:sistema_pos_tienda/ui/receive_screen.dart';
import 'package:sistema_pos_tienda/ui/send_screen.dart';

/// Pasar productos entre dos celulares, cada uno con su base y sus fotos.
void main() {
  late AppDatabase a, b;
  late Directory tmp, photosA, photosB;
  late String zip, drinks;

  setUp(() async {
    a = AppDatabase(NativeDatabase.memory());
    b = AppDatabase(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('envio');
    photosA = await Directory('${tmp.path}/a').create();
    photosB = await Directory('${tmp.path}/b').create();
    zip = '${tmp.path}/envio.zip';
    drinks = (await a.allSections()).firstWhere((s) => s.name == 'Bebidas').id;
  });
  tearDown(() async {
    await a.close();
    await b.close();
    await tmp.delete(recursive: true);
  });

  Future<String> coke({
    String size = '2 L',
    int price = 1300,
    String? id,
    AppDatabase? db,
    String? section,
    List<String> photos = const [],
  }) => (db ?? a).saveProduct(
    ProductDraft(
      id: id,
      sectionId: section ?? drinks,
      name: 'Coca-Cola',
      presentation: size,
      priceCents: price,
      photoPaths: photos,
      packages: const [
        PackageDraft(name: 'Paquete', units: 6, priceCents: 7500),
      ],
      tiers: const [(minQty: 3, unitPriceCents: 1250)],
    ),
  );

  Future<TransferFile> send(Set<String> ids, {bool photos = true}) async {
    final f = await a.buildTransfer(ids, withPhotos: photos);
    await f.write(zip, photosDir: photosA.path);
    return TransferFile.read(zip);
  }

  Future<void> receive(TransferFile f, List<IncomingItem> items) =>
      b.applyTransfer(f, items, filePath: zip, photosDir: photosB.path);

  test('solo van las secciones de los productos enviados', () async {
    final f = await send({await coke()});
    expect([for (final x in f.sections) x.name], ['Bebidas']);
  });

  test('producto nuevo llega completo, con foto y en su sección', () async {
    File('${photosA.path}/foto1.jpg').writeAsBytesSync([1, 2, 3, 4]);
    final id = await coke(photos: ['foto1.jpg']);
    await a.addFingerprint(
      productId: id,
      photoPath: 'foto1.jpg',
      histogram: '0.5,0.5',
      ocrText: 'coca cola',
      shape: 'AQID',
    );
    final f = await send({id});
    final items = await b.compareTransfer(f);
    expect(items.single.kind, IncomingKind.added);
    await receive(f, items);

    final d = (await b.watchProductDetail(id).first)!;
    expect(d.product.priceCents, 1300);
    expect(d.section.name, 'Bebidas');
    expect((await b.allSections()).length, 10); // no duplicó la sección
    expect(d.packages.single.priceCents, 7500);
    expect(d.tiers.single.unitPriceCents, 1250);
    expect(d.photos.single.localPath, 'foto1.jpg');
    expect(File('${photosB.path}/foto1.jpg').readAsBytesSync(), [1, 2, 3, 4]);
    // Se reconoce por foto sin volver a calcular nada.
    expect((await b.activeFingerprints()).single.ocrText, 'coca cola');
    expect(await b.photosWithoutFingerprint(), isEmpty);
    expect(d.product.tracksStock, isFalse);

    // Recibirlo otra vez no cambia ni duplica nada.
    expect((await b.compareTransfer(f)).single.kind, IncomingKind.same);
    await receive(f, items);
    expect((await b.activeFingerprints()).length, 1);
    expect((await b.allProductItems()).length, 1);
  });

  test('sin fotos: llega la huella y no borra la foto que ya tenía', () async {
    final id = await coke();
    await a.addFingerprint(
      productId: id,
      photoPath: null,
      histogram: '1',
      ocrText: 'coca',
      shape: 'AQID',
    );
    var f = await send({id});
    await receive(f, await b.compareTransfer(f));
    expect((await b.activeFingerprints()).single.shape, 'AQID');
    final sec = (await b.productById(id))!.sectionId;
    await coke(id: id, db: b, section: sec, photos: ['mia.jpg']);
    await coke(id: id, price: 1400);
    f = await send({id}, photos: false);
    final items = await b.compareTransfer(f);
    expect(items.single.kind, IncomingKind.price);
    await receive(f, items);
    final d = (await b.watchProductDetail(id).first)!;
    expect(d.product.priceCents, 1400);
    expect(d.photos.single.localPath, 'mia.jpg');
    expect((await b.activeFingerprints()).single.ocrText, 'coca');
  });

  test('el mismo producto creado aparte se actualiza, no se duplica', () async {
    final sec = (await b.allSections())
        .firstWhere((s) => s.name == 'Bebidas')
        .id;
    final mine = await b.saveProduct(
      ProductDraft(
        sectionId: sec,
        name: 'coca-cola',
        presentation: '2L',
        priceCents: 1200,
        stock: 5,
      ),
    );
    final id = await coke();
    final f = await send({id});
    final items = await b.compareTransfer(f);
    expect(items.single.local!.id, mine);
    expect(items.single.kind, IncomingKind.price);
    await receive(f, items);
    final all = await b.allProductItems();
    expect(all.single.product.priceCents, 1300);
    expect(all.single.product.stock, 5); // el stock no se toca
  });

  test('avisa si lo de este celular es más nuevo', () async {
    final id = await coke();
    final f = await send({id});
    await receive(f, await b.compareTransfer(f));
    final sec = (await b.productById(id))!.sectionId;
    // Las fechas se guardan con segundos.
    await b.customStatement("UPDATE audit_entries SET at = at + 5");
    await coke(id: id, db: b, section: sec, price: 1500);
    await b.customStatement("UPDATE audit_entries SET at = at + 5");
    final item = (await b.compareTransfer(f)).single;
    expect(item.kind, IncomingKind.price);
    expect(item.localIsNewer, isTrue);
    expect(item.suggested, isFalse);
  });

  test('lo que está en la papelera no vuelve solo', () async {
    final id = await coke();
    final f = await send({id});
    await receive(f, await b.compareTransfer(f));
    await b.deleteProduct(id);
    final item = (await b.compareTransfer(f)).single;
    expect(item.kind, IncomingKind.trashed);
    expect(item.suggested, isFalse);
    await receive(f, [item]);
    expect((await b.productById(id))!.deletedAt, isNull);
  });

  test('dice qué cambia además del precio', () async {
    final id = await coke();
    var f = await send({id});
    await receive(f, await b.compareTransfer(f));
    final other = (await a.allSections()).firstWhere(
      (s) => s.name == 'Lácteos',
    );
    await a.saveProduct(
      ProductDraft(
        id: id,
        sectionId: other.id,
        name: 'Coca-Cola Zero',
        presentation: '2 L',
        priceCents: 1300,
        packages: const [
          PackageDraft(name: 'Paquete', units: 6, priceCents: 7600),
        ],
        tiers: const [(minQty: 3, unitPriceCents: 1250)],
      ),
    );
    f = await send({id});
    final item = (await b.compareTransfer(f)).single;
    expect(item.kind, IncomingKind.other);
    expect(item.changes, ['nombre', 'sección', 'caja o paquete']);
    expect(item.sectionName, 'Lácteos');
  });

  test('crea la sección que falta', () async {
    await a.saveSection(name: 'Helados', icon: 'icecream', color: 0xFF112233);
    final sec = (await a.allSections()).firstWhere((s) => s.name == 'Helados');
    final id = await a.saveProduct(
      ProductDraft(sectionId: sec.id, name: 'Paleta', priceCents: 300),
    );
    final f = await send({id});
    final item = (await b.compareTransfer(f)).single;
    expect((item.sectionName, item.newSection), ('Helados', true));
    await receive(f, [item]);
    final d = (await b.watchProductDetail(id).first)!;
    expect(d.section.name, 'Helados');
    expect(d.section.icon, 'icecream');
  });

  test('solo lo cambiado desde una fecha; vender no cuenta', () async {
    final old = await coke(size: '1 L');
    await a.customStatement('UPDATE audit_entries SET at = at - 864000');
    await a.receiveStock(productId: old, qty: 3);
    final fresh = await coke();
    final since = DateTime.now().subtract(const Duration(days: 1));
    expect(await a.productIdsChangedSince(since), {fresh});
  });

  test('un ayudante no puede enviar ni recibir', () async {
    final id = await coke();
    final f = await send({id});
    const helper = Actor(id: 'x', name: 'Ana', role: 'helper');
    a.actor = helper;
    b.actor = helper;
    expect(send({id}), throwsA(isA<DbValidationException>()));
    expect(
      receive(f, await b.compareTransfer(f)),
      throwsA(isA<DbValidationException>()),
    );
  });

  group('archivos malos', () {
    Future<void> pack(Object? json, {String name = 'productos.json'}) async {
      final bytes = utf8.encode(jsonEncode(json));
      final ar = Archive()..add(ArchiveFile(name, bytes.length, bytes));
      File(zip).writeAsBytesSync(ZipEncoder().encode(ar));
    }

    Matcher says(String t) => throwsA(
      isA<DbValidationException>().having(
        (e) => e.message,
        'mensaje',
        contains(t),
      ),
    );

    test('otro archivo, vacío o cortado', () async {
      File(zip).writeAsStringSync('hola');
      await expectLater(TransferFile.read(zip), says('no es de esta app'));
      File(zip).writeAsBytesSync([]);
      await expectLater(TransferFile.read(zip), says('no es de esta app'));
      await pack({'a': 1}, name: 'otro.json');
      await expectLater(TransferFile.read(zip), says('no es de esta app'));
      final id = await coke();
      await send({id});
      final bytes = File(zip).readAsBytesSync();
      File(zip).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      await expectLater(TransferFile.read(zip), says('no es de esta app'));
    });

    test('versión nueva, precio malo y foto fuera de su carpeta', () async {
      final id = await coke();
      final good = (jsonDecode(jsonEncode((await send({id})).toJson())) as Map)
          .cast<String, dynamic>();
      await pack({...good, 'version': 99});
      await expectLater(TransferFile.read(zip), says('más nueva'));
      Map<String, dynamic> withProduct(Map<String, dynamic> change) => {
        ...good,
        'products': [
          {
            ...(good['products'] as List).first as Map<String, dynamic>,
            ...change,
          },
        ],
      };
      await pack(withProduct({'priceCents': -5}));
      await expectLater(TransferFile.read(zip), says('dañados'));
      await pack(
        withProduct({
          'photos': ['../../malo.jpg'],
        }),
      );
      await expectLater(TransferFile.read(zip), says('dañados'));
      await pack(withProduct({'sectionId': 'otra'}));
      await expectLater(TransferFile.read(zip), says('dañados'));
    });

    test('si algo falla no queda nada a medias', () async {
      File('${photosA.path}/foto1.jpg').writeAsBytesSync([1]);
      final one = await coke(photos: ['foto1.jpg']);
      final f = await send({one});
      final ok = (await b.compareTransfer(f)).single;
      final bad = IncomingItem(
        TransferProduct(
          id: 'z',
          sectionId: ok.incoming.sectionId,
          name: ' ',
          priceCents: 1,
          saleUnit: SaleUnit.unit,
          changedAt: DateTime.now(),
        ),
        IncomingKind.added,
      );
      await expectLater(
        receive(f, [ok, bad]),
        throwsA(isA<DbValidationException>()),
      );
      expect(await b.allProductItems(), isEmpty);
      expect(photosB.listSync(), isEmpty);
    });
  });

  test('un código que ya usa otro producto no frena el envío', () async {
    final id = await coke();
    await (a.update(a.products)..where((p) => p.id.equals(id))).write(
      const ProductsCompanion(barcode: Value('777')),
    );
    final sec = (await b.allSections()).first.id;
    await b.saveProduct(
      ProductDraft(
        sectionId: sec,
        name: 'Otro',
        barcode: '777',
        priceCents: 100,
      ),
    );
    final f = await send({id});
    await receive(f, await b.compareTransfer(f));
    expect((await b.productById(id))!.barcode, isNull);
  });

  testWidgets('mientras prepara el envío no se puede tocar nada', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PhotoStorage.initAt(photosA);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp.path,
    );
    // El menú de compartir queda abierto: nunca responde.
    final shared = <String>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (c) {
        shared.addAll(((c.arguments as Map)['paths'] as List).cast<String>());
        return Completer<Object?>().future;
      },
    );
    await tester.runAsync(coke);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(a)],
        child: MaterialApp(theme: buildTheme(), home: const SendScreen()),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    bool withPhotos() =>
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

    await settle();
    await tester.tap(find.text('Enviar 1 producto'));
    await tester.pump();
    // Tocar otra vez, u otra opción, no hace nada.
    await tester.tap(find.text('Enviar 1 producto'), warnIfMissed: false);
    await tester.tap(find.text('Con fotos'), warnIfMissed: false);
    await settle();
    expect(find.text('Preparando el archivo…'), findsOneWidget);
    expect(withPhotos(), isTrue);
    expect(shared, hasLength(1));
    expect(File(shared.single).existsSync(), isTrue);

    // Se abrió el menú de compartir: la pantalla ya queda libre.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(find.text('Preparando el archivo…'), findsNothing);
    await tester.tap(find.text('Con fotos'));
    await tester.pump();
    expect(withPhotos(), isFalse);
  });

  testWidgets('pantallas de enviar y recibir, letra grande', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    PhotoStorage.initAt(photosB);

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> show(AppDatabase db, Widget w) async {
      final go = GoRouter(
        initialLocation: '/x',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('INICIO')),
          GoRoute(path: '/x', builder: (_, _) => w),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp.router(theme: buildTheme(), routerConfig: go),
        ),
      );
      await settle();
    }

    await tester.runAsync(() async {
      await initializeDateFormatting('es');
      final one = await coke();
      var f = await send({one});
      await receive(f, await b.compareTransfer(f));
      await coke(id: one, price: 1450);
      await coke(size: '3 L retornable', price: 1700);
      f = await send(await a.productIdsChangedSince(DateTime(2020)));
    });

    await show(a, const SendScreen());
    expect(find.text('Enviar 2 productos'), findsOneWidget);
    await tester.tap(find.text('Elegir productos'));
    await settle();
    await tester.tap(find.text('Coca-Cola 2 L'));
    await settle();
    await tester.tap(find.text('Listo: 1 producto'));
    await settle();
    expect(find.text('Enviar 1 producto'), findsOneWidget);
    await tester.tap(find.text('Una sección'));
    await settle();
    expect(find.text('Nada para enviar'), findsOneWidget);

    await show(b, ReceiveScreen(path: zip));
    expect(find.text('Nuevos (1)'), findsOneWidget);
    expect(find.text('Con otro precio (1)'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await settle();
    expect(
      find.text('Cambia de Bs\u00A013,00 a Bs\u00A014,50'),
      findsOneWidget,
    );
    expect(find.text('Bebidas'), findsWidgets);
    // Sin marcar, dice con qué precio se queda.
    await tester.tap(find.text('Coca-Cola 2 L'));
    await settle();
    expect(find.text('Se queda en Bs\u00A013,00'), findsOneWidget);
    expect(find.text('Guardar 1 de 2'), findsOneWidget);
    await tester.tap(find.text('Coca-Cola 2 L'));
    await settle();
    await tester.tap(find.text('Guardar 2 de 2'));
    await settle();
    expect(find.text('INICIO'), findsOneWidget);
    final prices = (await tester.runAsync(b.allProductItems))!
        .map((i) => i.product.priceCents)
        .toSet();
    expect(prices, {1450, 1700});

    await show(b, ReceiveScreen(path: zip));
    expect(find.textContaining('Ya tiene todo al día'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
