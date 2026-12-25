import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sistema_pos_tienda/app.dart';
import 'package:sistema_pos_tienda/data/account.dart';
import 'package:sistema_pos_tienda/data/cloud.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/providers.dart';

/// Una nube de mentira, con las mismas reglas que supabase/01_cuentas.sql.
class FakeCloud extends Fake implements Cloud {
  final users = <String, String>{};
  final accounts = <String, CloudAccount>{};
  String? current;
  bool offline = false;

  /// Se corta la conexión justo antes de crear la tienda.
  bool failCreate = false;

  void _net() {
    if (offline) throw CloudException.noInternet;
  }

  @override
  bool get hasSession => current != null;

  @override
  Future<bool> signUp(String email, String password) async {
    _net();
    if (users.containsKey(email)) return false;
    users[email] = password;
    current = email;
    return true;
  }

  @override
  Future<void> signIn(String email, String password) async {
    _net();
    if (users[email] != password) {
      throw const CloudException('El correo o la contraseña no son correctos.');
    }
    current = email;
  }

  @override
  Future<void> signOut() async => current = null;

  @override
  Future<void> createStore(String storeName, String myName) async {
    _net();
    if (failCreate) throw CloudException.noInternet;
    accounts.putIfAbsent(
      current!,
      () => (
        memberId: 'm-$current',
        name: myName,
        role: 'owner',
        storeId: 's-$current',
        storeName: storeName,
        lastSeq: 0,
      ),
    );
  }

  void set(String email, {String? role, String? storeName}) {
    final a = accounts[email]!;
    accounts[email] = (
      memberId: a.memberId,
      name: a.name,
      role: role ?? a.role,
      storeId: a.storeId,
      storeName: storeName ?? a.storeName,
      lastSeq: 0,
    );
  }

  @override
  Future<void> renameStore(String name) async {
    _net();
    set(current!, storeName: name);
  }

  @override
  Future<CloudAccount?> myAccount() async {
    _net();
    return accounts[current];
  }

  @override
  Future<List<Map<String, dynamic>>> push(
    String batch,
    List<Map<String, dynamic>> changes,
  ) async => [
    for (final c in changes)
      {'kind': c['kind'], 'id': c['id'], 'ok': true, 'seq': 1, 'qty': null},
  ];

  @override
  Future<CloudPage> pull(int after) async =>
      (rows: <Map<String, dynamic>>[], last: 1, more: false);
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  late AppDatabase db;
  late FakeCloud cloud;
  late ProviderContainer c;

  ProviderContainer open() => ProviderContainer(
    overrides: [
      dbProvider.overrideWithValue(db),
      cloudProvider.overrideWithValue(cloud),
    ],
  );
  AccountController account() => c.read(accountProvider.notifier);
  Future<void> create([String email = 'rosa@x.com']) => account().createStore(
    storeName: 'Doña Rosa',
    myName: 'Rosa',
    email: email,
    password: 'secreta123',
  );
  Matcher fails(String text) => throwsA(
    isA<CloudException>().having((e) => e.message, 'message', contains(text)),
  );

  group('cuenta', () {
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      cloud = FakeCloud();
      c = open();
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    test('crear la tienda deja al que la crea como principal', () async {
      await create();
      expect(c.read(accountProvider)!.role, 'owner');
      expect(await db.getSetting(AppDatabase.storeNameKey), 'Doña Rosa');
      // El registro ya dice quién fue.
      await db.saveSection(name: 'Juguetes', icon: 'toy', color: 0);
      expect((await db.watchAudit().first).first.actorName, 'Rosa');
    });

    test('al abrir de nuevo, sin internet, sigue dentro', () async {
      await create();
      c.dispose();
      cloud.offline = true;
      c = open();
      await account().load();
      await account().refresh();
      expect(c.read(accountProvider)!.name, 'Rosa');
      expect(c.read(accountProvider)!.signedOut, isFalse);
      expect(db.actor.name, 'Rosa');
    });

    test('si se corta a la mitad, repetir termina de crearla', () async {
      cloud.failCreate = true;
      await expectLater(create(), fails('No hay conexión'));
      expect(c.read(accountProvider), isNull);
      cloud.failCreate = false;
      await create();
      expect(c.read(accountProvider)!.signedOut, isFalse);
      expect(cloud.accounts, hasLength(1));
    });

    test('correo ya usado con otra contraseña', () async {
      cloud.users['rosa@x.com'] = 'otra';
      await expectLater(create(), fails('ya tiene una cuenta'));
    });

    test('no mezcla los productos de dos tiendas', () async {
      await create();
      await account().signOut();
      await expectLater(create('otra@x.com'), fails('otra tienda'));
      expect(c.read(accountProvider)!.signedOut, isTrue);
      expect(cloud.hasSession, isFalse);
      await account().signIn('rosa@x.com', 'secreta123');
      expect(c.read(accountProvider)!.signedOut, isFalse);
    });

    test('cambio de tipo, de nombre y cuenta quitada', () async {
      await create();
      cloud.set('rosa@x.com', role: 'helper', storeName: 'La Esquina');
      await account().refresh();
      expect(db.actor.canCustomize, isFalse);
      expect(await db.getSetting(AppDatabase.storeNameKey), 'La Esquina');
      await expectLater(
        account().renameStore('X'),
        throwsA(isA<DbValidationException>()),
      );
      cloud.accounts.clear();
      await account().refresh();
      expect(c.read(accountProvider)!.signedOut, isTrue);
    });

    test('sin internet no cambia el nombre a medias', () async {
      await create();
      cloud.offline = true;
      await expectLater(account().renameStore('Nueva'), fails('conexión'));
      expect(await db.getSetting(AppDatabase.storeNameKey), 'Doña Rosa');
    });
  });

  testWidgets('crear tienda, cerrar sesión y entrar, letra grande', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    cloud = FakeCloud();
    c = open();
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await settle();
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    router.go('/');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const App()),
    );
    await settle();
    await tap(find.byTooltip('Más opciones'));
    await tester.ensureVisible(find.text('Mi cuenta'));
    await tester.pump();
    await tap(find.text('Mi cuenta'));
    await tap(find.text('Crear mi tienda'));
    await tap(find.text('Crear tienda'));
    expect(find.text('Escriba un correo válido'), findsOneWidget);
    await tester.enterText(field('Nombre de la tienda'), 'Tienda Rosa');
    await tester.enterText(field('Su nombre'), 'Rosa');
    await tester.enterText(field('Correo'), 'rosa@x.com');
    await tester.enterText(field('Contraseña'), 'secreta123');
    await tap(find.text('Crear tienda'));
    expect(find.text('Tienda Rosa'), findsOneWidget);

    await tap(find.byTooltip('Más opciones'));
    await tester.ensureVisible(find.text('Mi cuenta'));
    await tester.pump();
    await tap(find.text('Mi cuenta'));
    expect(find.text('Principal'), findsOneWidget);
    await tap(find.text('Cerrar sesión'));
    await tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    // Bloqueada: no se ve nada de la tienda.
    expect(find.text('Entrar a la tienda'), findsOneWidget);
    expect(find.text('Sacar foto'), findsNothing);
    await tester.enterText(field('Correo'), 'rosa@x.com');
    await tester.enterText(field('Contraseña'), 'mala');
    await tap(find.text('Entrar'));
    expect(find.textContaining('no son correctos'), findsOneWidget);
    await tester.enterText(field('Contraseña'), 'secreta123');
    await tap(find.text('Entrar'));
    expect(find.text('Sacar foto'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}
