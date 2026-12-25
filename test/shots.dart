// Saca imágenes de las pantallas para revisar el diseño (no es una prueba).
// flutter test --update-goldens test/shots.dart
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/core/theme.dart';
import 'package:sistema_pos_tienda/data/account.dart';
import 'package:sistema_pos_tienda/data/cloud.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/db/prices.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/transfer_file.dart';
import 'package:sistema_pos_tienda/data/worker_mode.dart';
import 'package:sistema_pos_tienda/ui/account_screens.dart';
import 'package:sistema_pos_tienda/ui/audit_screen.dart';
import 'package:sistema_pos_tienda/ui/backup_screen.dart';
import 'package:sistema_pos_tienda/ui/customize_screen.dart';
import 'package:sistema_pos_tienda/ui/identify_screen.dart';
import 'package:sistema_pos_tienda/ui/members_screen.dart';
import 'package:sistema_pos_tienda/ui/menu_screen.dart';
import 'package:sistema_pos_tienda/ui/missing_screen.dart';
import 'package:sistema_pos_tienda/ui/prices_screen.dart';
import 'package:sistema_pos_tienda/ui/product_detail_screen.dart';
import 'package:sistema_pos_tienda/ui/receive_screen.dart';
import 'package:sistema_pos_tienda/ui/section_form.dart';
import 'package:sistema_pos_tienda/ui/send_screen.dart';
import 'package:sistema_pos_tienda/ui/worker_screens.dart';

Future<void> _fonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['regular', 'medium', 'bold', 'black']) {
    roboto.addFont(
      File('$dir/roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();
}

class _ShotCloud extends Fake implements Cloud {
  @override
  bool get hasSession => true;
  @override
  Future<List<CloudMember>> members() async => [
    (id: '1', name: 'Rosa', role: 'owner', active: true),
    (id: '2', name: 'Luis', role: 'manager', active: true),
    (id: '3', name: 'Ana', role: 'helper', active: true),
  ];
  @override
  Future<List<CloudInvite>> invites() async => [
    (code: '7F3A29BC41', name: 'Eva', role: 'helper'),
  ];
}

void main() {
  testWidgets('imágenes', (tester) async {
    await tester.runAsync(() async {
      await initializeDateFormatting('es');
      await _fonts();
    });
    tester.view.physicalSize = const Size(780, 1690);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    late List<Section> sections;
    late String coke;
    await tester.runAsync(() async {
      sections = await db.allSections();
      final drinks = sections.firstWhere((s) => s.name == 'Bebidas').id;
      Future<String> add(
        String n,
        String? b,
        String? s,
        int c, {
        double q = 0,
      }) => db.saveProduct(
        ProductDraft(
          sectionId: drinks,
          name: n,
          brand: b,
          presentation: s,
          priceCents: c,
          stock: q,
        ),
      );
      await add('Coca-Cola', null, '1 L', 800);
      coke = await add('Coca-Cola', null, '2 L', 1300, q: 12);
      await add('Coca-Cola', null, '3 L', 1700);
      await add('Power', 'Powerade', '500 ml', 850);
      await add('Agua sin gas', 'Vital', '2 L', 700);
    });

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shots/$name.png'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const App(),
      ),
    );
    await settle();
    await shot('1_inicio');
    router.push(
      '/section/${sections.firstWhere((s) => s.name == 'Bebidas').id}',
    );
    await settle();
    await shot('2_seccion');
    router.push('/product/$coke');
    await settle();
    await shot('3_ficha');
    router.push('/product/new?like=$coke');
    await settle();
    await shot('4_formulario');
    final items = (await tester.runAsync(db.allProductItems))!;

    Future<void> alone(String name, Widget w) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: w,
          ),
        ),
      );
      await settle();
      await shot(name);
    }

    await alone('5_seccion_form', SectionFormScreen(section: sections[2]));
    List<ProductListItem> named(String n) => [
      for (final i in items)
        if (i.product.name == n) i,
    ];
    await alone(
      '6_resultado',
      Scaffold(
        appBar: AppBar(title: const Text('¿Cuánto cuesta?')),
        body: ListView(
          children: [
            FamilyCard(items: named('Coca-Cola'), best: true, onTap: (_) {}),
            FamilyCard(items: named('Power'), best: false, onTap: (_) {}),
          ],
        ),
      ),
    );
    await alone('7_enviar', const SendScreen());
    // Un archivo con cosas nuevas y otro precio, para ver cómo se recibe.
    final zip = '${Directory.systemTemp.path}/muestra_envio.zip';
    await tester.runAsync(() async {
      final f = await db.buildTransfer({
        for (final i in items) i.product.id,
      }, withPhotos: false);
      final x = f.products;
      TransferProduct copy(TransferProduct o, String id, String n, int c) =>
          TransferProduct(
            id: id,
            sectionId: o.sectionId,
            name: n,
            presentation: o.presentation,
            priceCents: c,
            saleUnit: o.saleUnit,
            changedAt: DateTime.now().add(const Duration(minutes: 1)),
          );
      await TransferFile(
        createdAt: DateTime.now(),
        author: 'Dueña',
        withPhotos: false,
        sections: f.sections,
        products: [
          copy(x.first, 'n1', 'Fanta', 1200),
          copy(x.first, 'n2', 'Sprite', 1200),
          copy(x.first, x.first.id, x.first.name, x.first.priceCents + 150),
          ...x.skip(2),
        ],
      ).write(zip, photosDir: Directory.systemTemp.path);
    });
    await alone('8_recibir', ReceiveScreen(path: zip));
    await tester.runAsync(
      () => db.saveSetting(AppDatabase.storeNameKey, 'Tienda Doña Rosa'),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo.png'),
        tester.element(find.byType(MaterialApp)),
      ),
    );
    await alone('10_personalizar', const CustomizeScreen());
    await alone('9_registro', const AuditScreen());
    await alone('11_modo_trabajador', const WorkerModeScreen());
    await alone('12_pin', const UnlockScreen());
    // La ficha como la ve un trabajador.
    final c = ProviderContainer(overrides: [dbProvider.overrideWithValue(db)]);
    await tester.runAsync(
      () => c
          .read(workerModeProvider.notifier)
          .activate(name: 'Ana', pin: '1234', recoveryCode: '12345678'),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: ProductDetailScreen(productId: coke),
        ),
      ),
    );
    await settle();
    await shot('13_ficha_trabajador');
    // Con cuenta, contra una nube de mentira.
    await tester.runAsync(() async {
      await db.deleteSetting('worker_mode');
      await db.reportMissing(query: 'Sprite 2 L');
      await db.saveSetting(
        'account',
        const Account(
          memberId: '1',
          name: 'Rosa',
          role: 'owner',
          storeId: 's',
        ).toJson(),
      );
    });
    final c2 = ProviderContainer(
      overrides: [
        dbProvider.overrideWithValue(db),
        cloudProvider.overrideWithValue(_ShotCloud()),
      ],
    );
    await tester.runAsync(() => c2.read(accountProvider.notifier).load());
    for (final (name, w) in const [
      ('14_menu', MenuScreen()),
      ('15_precios', PricesScreen()),
      ('16_falta', MissingScreen()),
      ('17_copia', BackupScreen()),
      ('18_cuentas', MembersScreen()),
      ('19_mi_cuenta', AccountScreen()),
      ('20_me_invitaron', JoinStoreScreen()),
    ]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          key: ValueKey(name),
          container: c2,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: w,
          ),
        ),
      );
      await settle();
      await shot(name);
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    c2.dispose();
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(db.close);
  });
}
