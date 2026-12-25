// Cuentas y sincronización contra una base PostgreSQL de verdad con
// supabase/mi_tienda.sql. Necesita la nube de prueba encendida:
//   node tool/nube_prueba/servidor.mjs
//   flutter test --dart-define=NUBE=1 test/cloud_sync_test.dart
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_pos_tienda/data/account.dart';
import 'package:sistema_pos_tienda/data/cloud.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/db/sync_db.dart';
import 'package:sistema_pos_tienda/data/photo_storage.dart';
import 'package:sistema_pos_tienda/data/providers.dart';
import 'package:sistema_pos_tienda/data/sync.dart';

const _on = bool.hasEnvironment('NUBE');

Future<dynamic> _call(Map<String, Object?> body) async {
  final client = HttpClient();
  try {
    final req = await client.post('127.0.0.1', 54999, '/');
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close();
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    if (j['error'] != null) {
      throw CloudException('${j['error']}');
    }
    return j['ok'];
  } finally {
    client.close();
  }
}

/// Lo mismo que SupabaseCloud, hablando con la nube de prueba.
class TestCloud implements Cloud {
  String? user;
  bool offline = false;

  /// La nube guarda, pero la respuesta no llega.
  bool loseAnswer = false;

  Future<List<dynamic>> sql(String q, [List<Object?> p = const []]) async {
    if (offline) throw CloudException.noInternet;
    return await _call({'user': user, 'query': q, 'params': p}) as List;
  }

  Future<dynamic> _one(String q, [List<Object?> p = const []]) async =>
      ((await sql(q, p)).first as Map).values.first;

  @override
  bool get hasSession => user != null;
  @override
  Future<bool> signUp(String email, String password) async {
    final id = await _call({
      'admin': 'signUp',
      'params': {'email': email, 'password': password},
    });
    if (id == null) return false;
    user = id as String;
    return true;
  }

  @override
  Future<void> signIn(String email, String password) async {
    final id = await _call({
      'admin': 'signIn',
      'params': {'email': email, 'password': password},
    });
    if (id == null) throw const CloudException('no son correctos');
    user = id as String;
  }

  @override
  Future<void> signOut() async => user = null;
  @override
  Future<void> createStore(String s, String m) =>
      sql(r'select create_store($1, $2)', [s, m]);
  @override
  Future<void> renameStore(String n) => sql(r'select rename_store($1)', [n]);
  @override
  Future<CloudAccount?> myAccount() async {
    final r = (await sql('select * from my_account()')).firstOrNull as Map?;
    if (r == null) return null;
    return (
      memberId: r['member_id'] as String,
      name: r['name'] as String,
      role: r['role'] as String,
      storeId: r['store_id'] as String,
      storeName: r['store_name'] as String,
      lastSeq: r['last_seq'] as int,
    );
  }

  @override
  Future<void> joinStore(String c) => sql(r'select join_store($1)', [c]);
  @override
  Future<List<CloudMember>> members() async => [
    for (final r in await sql(
      'select id, name, role, active from members where active '
      'order by created_at',
    ))
      (
        id: r['id'] as String,
        name: r['name'] as String,
        role: r['role'] as String,
        active: r['active'] as bool,
      ),
  ];
  @override
  Future<List<CloudInvite>> invites() async => [
    for (final r in await sql('select code, name, role from invites'))
      (
        code: r['code'] as String,
        name: r['name'] as String,
        role: r['role'] as String,
      ),
  ];
  @override
  Future<String> createInvite(String n, String r) async =>
      await _one(r'select create_invite($1, $2)', [n, r]) as String;
  @override
  Future<void> cancelInvite(String c) => sql(r'select cancel_invite($1)', [c]);
  @override
  Future<void> setMember(CloudMember m) => sql(
    r'select set_member($1, $2, $3, $4)',
    [m.id, m.name, m.role, m.active],
  );
  @override
  Future<List<Map<String, dynamic>>> push(
    String batch,
    List<Map<String, dynamic>> changes,
  ) async {
    final r = await _one(r'select push_changes($1, $2)', [batch, changes]);
    if (loseAnswer) {
      loseAnswer = false;
      throw CloudException.noInternet;
    }
    return (r as List).cast();
  }

  @override
  Future<CloudPage> pull(int after) async {
    final r = await _one(r'select pull_changes($1)', [after]) as Map;
    return (
      rows: (r['rows'] as List).cast<Map<String, dynamic>>(),
      last: r['last'] as int,
      more: r['more'] as bool,
    );
  }

  @override
  Future<void> uploadPhoto(String s, String n, File f) => sql(
    "insert into storage.objects values ('fotos', \$1, \$2)",
    ['$s/$n', base64Encode(f.readAsBytesSync())],
  );
  @override
  Future<Uint8List?> downloadPhoto(String s, String n) async {
    final r = await sql(r'select body from storage.objects where name = $1', [
      '$s/$n',
    ]);
    return r.isEmpty ? null : base64Decode(r.first['body'] as String);
  }
}

/// Un celular: su base, su sesión y sus fotos.
class Phone {
  Phone(String name)
    : photos = Directory.systemTemp.createTempSync('cel_$name');
  final Directory photos;
  final db = AppDatabase(NativeDatabase.memory());
  final cloud = TestCloud();
  late final c = ProviderContainer(
    overrides: [
      dbProvider.overrideWithValue(db),
      cloudProvider.overrideWithValue(cloud),
    ],
  );
  AccountController get account => c.read(accountProvider.notifier);

  Future<void> sync() async {
    PhotoStorage.initAt(photos);
    await c.read(syncProvider.notifier).sync();
  }

  SyncStatus get status => c.read(syncProvider);

  Future<Product> product(String name) async =>
      (await db.select(db.products).get()).firstWhere((p) => p.name == name);

  Future<void> sell(String name, double qty) async => db.recordSale(
    lines: [SaleLine(product: await product(name), qty: qty)],
    payment: PaymentMethod.cash,
  );

  Future<void> close() async {
    c.dispose();
    await db.close();
    photos.deleteSync(recursive: true);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Phone rosa;
  final phones = <Phone>[];
  Phone phone(String n) {
    final p = Phone(n);
    phones.add(p);
    return p;
  }

  Future<String> add(
    Phone p,
    String name,
    int cents, {
    List<String> photos = const [],
  }) async => p.db.saveProduct(
    ProductDraft(
      sectionId: (await p.db.allSections()).first.id,
      name: name,
      priceCents: cents,
      photoPaths: photos,
      packages: const [PackageDraft(name: 'Caja', units: 6, priceCents: 4500)],
      tiers: const [(minQty: 12, unitPriceCents: 700)],
    ),
  );

  Future<Phone> invite(String name, String role) async {
    final code = await rosa.cloud.createInvite(name, role);
    final p = phone(name);
    await p.account.joinStore(
      code: '${code.substring(0, 5)}-${code.substring(5).toLowerCase()}',
      email: '$name@x.com',
      password: 'secreta123',
    );
    await p.sync();
    expect(p.status.error, isNull);
    return p;
  }

  setUp(() async {
    await _call({'admin': 'reset'});
    rosa = phone('rosa');
    final id = await add(rosa, 'Arroz', 800);
    await rosa.db.receiveStock(productId: id, qty: 10, totalCostCents: 5000);
    await rosa.account.createStore(
      storeName: 'Doña Rosa',
      myName: 'Rosa',
      email: 'rosa@x.com',
      password: 'secreta123',
    );
    await rosa.sync();
    expect(rosa.status.error, isNull);
  });
  tearDown(() async {
    for (final p in phones) {
      await p.close();
    }
    phones.clear();
  });

  group('nube', skip: _on ? false : 'hace falta la nube de prueba', () {
    test(
      'un celular nuevo recibe la tienda, sin costos si es trabajador',
      () async {
        final ana = await invite('ana', 'helper');
        final p = await ana.product('Arroz');
        expect((p.priceCents, p.stock, p.tracksStock), (800, 10, true));
        final d = (await ana.db.watchProductDetail(p.id).first)!;
        expect(d.packages.single.units, 6);
        expect(d.tiers.single.unitPriceCents, 700);
        // Las secciones de fábrica no quedan repetidas.
        expect(await ana.db.allSections(), hasLength(10));
        final lot = (await ana.db.select(ana.db.stockLots).get()).single;
        expect(lot.totalCostCents, isNull);
        expect(await ana.db.select(ana.db.auditEntries).get(), isEmpty);
        expect(ana.db.actor.canEdit, isFalse);
        // Y nada queda dando vueltas.
        expect(await ana.db.localChanges('helper'), isEmpty);
        expect(await rosa.db.localChanges('owner'), isEmpty);
      },
    );

    test('los precios nuevos llegan a los demás', () async {
      final ana = await invite('ana', 'helper');
      final id = (await rosa.product('Arroz')).id;
      await rosa.db.changePrices({id: 950});
      await add(rosa, 'Azúcar', 700);
      await rosa.sync();
      await ana.sync();
      expect((await ana.product('Arroz')).priceCents, 950);
      expect((await ana.product('Azúcar')).priceCents, 700);
    });

    test('dos venden a la vez sin internet y el stock cuadra', () async {
      final ana = await invite('ana', 'helper');
      final luis = await invite('luis', 'manager');
      await ana.sell('Arroz', 3);
      await luis.sell('Arroz', 2);
      await rosa.sell('Arroz', 1);
      for (final p in [ana, luis, rosa, ana, luis]) {
        await p.sync();
      }
      for (final p in [ana, luis, rosa]) {
        expect((await p.product('Arroz')).stock, 4);
      }
      final day = await rosa.db.watchSalesDay(DateTime.now()).first;
      expect((day.count, day.totalCents), (3, 4800));
      // El costo que Ana no ve, Rosa sí: (8 - 5) x 6 unidades.
      expect((day.profitCents, day.withoutCostCents), (1800, 0));
    });

    test('si se corta la respuesta no descuenta dos veces', () async {
      final ana = await invite('ana', 'helper');
      await ana.sell('Arroz', 3);
      ana.cloud.loseAnswer = true;
      await ana.sync();
      expect(ana.status.error, isNotNull);
      await ana.sell('Arroz', 1); // sigue vendiendo
      await ana.sync();
      await rosa.sync();
      expect((await ana.product('Arroz')).stock, 6);
      expect((await rosa.product('Arroz')).stock, 6);
      expect((await rosa.db.watchSalesDay(DateTime.now()).first).count, 2);
    });

    test('vender no pisa un precio que cambió otra persona', () async {
      final luis = await invite('luis', 'manager');
      final id = (await rosa.product('Arroz')).id;
      await rosa.db.changePrices({id: 950});
      await rosa.sync();
      await luis.sell('Arroz', 1); // Luis todavía tiene el precio viejo
      await luis.sync();
      await rosa.sync();
      expect((await luis.product('Arroz')).priceCents, 950);
      expect((await rosa.product('Arroz')).priceCents, 950);
      expect((await rosa.product('Arroz')).stock, 9);
    });

    test('dos cambian el mismo precio: queda el último', () async {
      final luis = await invite('luis', 'manager');
      final id = (await rosa.product('Arroz')).id;
      await luis.db.changePrices({id: 900});
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await rosa.db.changePrices({id: 1000});
      await rosa.sync();
      await luis.sync(); // llega tarde con el más viejo
      await rosa.sync();
      expect((await luis.product('Arroz')).priceCents, 1000);
      expect((await rosa.product('Arroz')).priceCents, 1000);
      expect(await luis.db.localChanges('manager'), isEmpty);
    });

    test(
      'anular una venta de otro celular devuelve el stock a todos',
      () async {
        final ana = await invite('ana', 'helper');
        await ana.sell('Arroz', 4);
        await ana.sync();
        await rosa.sync();
        final sale = (await rosa.db.watchSalesDay(DateTime.now()).first).sales;
        await rosa.db.voidSale(sale.single.sale.id);
        await rosa.sync();
        await ana.sync();
        expect((await rosa.product('Arroz')).stock, 10);
        expect((await ana.product('Arroz')).stock, 10);
      },
    );

    test('las fotos llegan y borrar también', () async {
      File('${rosa.photos.path}/foto-1.jpg').writeAsBytesSync([1, 2, 3]);
      final id = await add(rosa, 'Fanta', 900, photos: ['foto-1.jpg']);
      await rosa.sync();
      final ana = await invite('ana', 'helper');
      expect(File('${ana.photos.path}/foto-1.jpg').readAsBytesSync(), [
        1,
        2,
        3,
      ]);
      await rosa.db.deleteProduct(id);
      await rosa.sync();
      await ana.sync();
      expect((await ana.product('Fanta')).deletedAt, isNotNull);
    });

    test('lo que falta registrar le llega a la dueña', () async {
      final ana = await invite('ana', 'helper');
      await ana.db.reportMissing(query: 'Sprite 2 L');
      await ana.sync();
      await rosa.sync();
      final m = (await rosa.db.watchMissed().first).single;
      expect((m.query, m.actorName), ('Sprite 2 L', 'ana'));
    });

    test('la nube no obedece a un trabajador que hace trampa', () async {
      final ana = await invite('ana', 'helper');
      final p = await ana.product('Arroz');
      final lot = (await ana.db.select(ana.db.stockLots).get()).single;
      final r = await ana.cloud.push(newId(), [
        {
          'kind': 'product',
          'id': p.id,
          'data': {
            'product': {'price_cents': 1},
          },
          'at': 9e14,
          'base': 999,
        },
        {
          'kind': 'lot',
          'id': lot.id,
          'data': {},
          'at': 9e14,
          'base': 999,
          'delta': 50,
        },
        {
          'kind': 'sale',
          'id': 'x',
          'data': {
            'sale': {'seller_id': 'otra'},
          },
          'at': 1,
          'base': 0,
        },
        {'kind': 'supplier', 'id': 'x', 'data': {}, 'at': 1, 'base': 0},
      ]);
      expect(r.map((x) => x['ok']), everyElement(isFalse));
      for (final q in [
        'select * from shared_rows',
        'select * from applied_batches',
        "update members set role = 'owner'",
        "insert into invites values ('A', null, 'a', 'owner')",
        "select create_invite('a', 'owner')",
      ]) {
        await expectLater(
          ana.cloud.sql(q),
          throwsA(isA<CloudException>()),
          reason: q,
        );
      }
      expect(await ana.cloud.invites(), isEmpty);
      await rosa.sync();
      expect((await rosa.product('Arroz')).priceCents, 800);
      expect((await rosa.product('Arroz')).stock, 10);
    });

    test('otra tienda no ve nada de esta', () async {
      final otro = phone('otro');
      await otro.account.createStore(
        storeName: 'Otra',
        myName: 'Otro',
        email: 'otro@x.com',
        password: 'secreta123',
      );
      await otro.sync();
      expect((await otro.db.allProductItems()), isEmpty);
      expect(await otro.cloud.members(), hasLength(1));
      final rosaStore = rosa.c.read(accountProvider)!.storeId;
      File('${otro.photos.path}/a.jpg').writeAsBytesSync([1]);
      await expectLater(
        otro.cloud.uploadPhoto(
          rosaStore,
          'a.jpg',
          File('${otro.photos.path}/a.jpg'),
        ),
        throwsA(isA<CloudException>()),
      );
      // Sin entrar, nada.
      final nadie = TestCloud();
      for (final q in ['select * from stores', 'select pull_changes(0)']) {
        await expectLater(nadie.sql(q), throwsA(isA<CloudException>()));
      }
    });

    test(
      'quitar una cuenta la deja fuera, y siempre queda una principal',
      () async {
        final ana = await invite('ana', 'helper');
        final members = await rosa.cloud.members();
        final m = {for (final x in members) x.name: x};
        await expectLater(
          rosa.cloud.setMember((
            id: m['Rosa']!.id,
            name: 'Rosa',
            role: 'helper',
            active: true,
          )),
          throwsA(isA<CloudException>()),
        );
        await rosa.cloud.setMember((
          id: m['ana']!.id,
          name: 'ana',
          role: 'helper',
          active: false,
        ));
        await ana.sync();
        expect(ana.c.read(accountProvider)!.signedOut, isTrue);
        await expectLater(
          ana.account.signIn('ana@x.com', 'secreta123'),
          throwsA(isA<CloudException>()),
        );
      },
    );

    test('un código sirve una sola vez', () async {
      final code = await rosa.cloud.createInvite('Ana', 'helper');
      final ana = phone('a'), eva = phone('e');
      await ana.account.joinStore(code: code, email: 'a@x', password: 'x');
      await expectLater(
        eva.account.joinStore(code: code, email: 'e@x', password: 'x'),
        throwsA(isA<CloudException>()),
      );
      expect(eva.c.read(accountProvider), isNull);
    });

    test('subir de trabajador a encargado trae lo que no veía', () async {
      final ana = await invite('ana', 'helper');
      final id = (await rosa.cloud.members()).last.id;
      await rosa.cloud.setMember((
        id: id,
        name: 'ana',
        role: 'manager',
        active: true,
      ));
      await ana.sync();
      final lot = (await ana.db.select(ana.db.stockLots).get()).single;
      expect(lot.totalCostCents, 5000);
      expect(ana.db.actor.canEdit, isTrue);
      final p = await ana.product('Arroz');
      await ana.db.changePrices({p.id: 990});
      await ana.sync();
      await rosa.sync();
      expect((await rosa.product('Arroz')).priceCents, 990);
    });

    test('no borra lo de un celular sin preguntar', () async {
      final viejo = phone('viejo');
      await add(viejo, 'Lo mío', 100);
      await expectLater(
        viejo.account.signIn('rosa@x.com', 'secreta123'),
        throwsA(isA<ReplaceShopNeeded>()),
      );
      expect((await viejo.db.allProductItems()).single.product.name, 'Lo mío');
      expect(viejo.c.read(accountProvider), isNull);
      await viejo.account.replaceShop();
      await viejo.sync();
      expect((await viejo.db.allProductItems()).single.product.name, 'Arroz');
      // La dueña en su celular nuevo ve también sus costos y el registro.
      expect(await viejo.db.select(viejo.db.auditEntries).get(), isNotEmpty);
    });

    test('más de una página de cosas', () async {
      await rosa.db.transaction(() async {
        for (var i = 0; i < 600; i++) {
          await add(rosa, 'Producto $i', 100 + i);
        }
      });
      await rosa.sync();
      expect(rosa.status.error, isNull);
      final ana = await invite('ana', 'helper');
      expect(await ana.db.allProductItems(), hasLength(601));
    }, timeout: const Timeout(Duration(seconds: 90)));
  });
}
