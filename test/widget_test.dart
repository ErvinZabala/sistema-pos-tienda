import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_pos_tienda/core/money.dart';
import 'package:sistema_pos_tienda/core/text_utils.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('texto y dinero', () {
    test('normalize quita tildes y mayúsculas', () {
      expect(normalize('  Jabón  BOLÍVAR '), 'jabon bolivar');
      expect(normalize('Ñandú'), 'nandu');
    });

    test('precios en centavos', () {
      expect(parseBsToCents('8,50'), 850);
      expect(parseBsToCents('8.5'), 850);
      expect(parseBsToCents('Bs 12'), 1200);
      expect(parseBsToCents('abc'), isNull);
      expect(parseBsToCents('-1'), isNull);
      expect(formatBs(850), 'Bs 8,50');
      expect(centsToInput(2700), '27,00');
    });

    test('cantidades', () {
      expect(formatQty(30), '30');
      expect(formatQty(0.5), '0,5');
      expect(parseQty('1,5'), 1.5);
    });
  });

  group('base de datos', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('crea las 10 secciones iniciales en orden', () async {
      final sections = await db.watchSections().first;
      expect(sections, hasLength(10));
      expect(sections.first.section.name, 'Abarrotes');
      expect(sections.last.section.name, 'Bazar / Varios');
    });

    test('guarda producto con presentaciones y precio por mayor', () async {
      final section = (await db.allSections()).first;
      final id = await db.saveProduct(ProductDraft(
        sectionId: section.id,
        name: 'Huevo',
        priceCents: 100,
        stock: 90,
        packages: [(name: 'Maple', units: 30, priceCents: 2700)],
        tiers: [(minQty: 12, unitPriceCents: 90)],
      ));
      final d = await db.watchProductDetail(id).first;
      expect(d!.product.name, 'Huevo');
      expect(d.packages.single.units, 30);
      expect(d.tiers.single.unitPriceCents, 90);

      // Editar reemplaza las presentaciones, no las duplica.
      await db.saveProduct(ProductDraft(
        id: id,
        sectionId: section.id,
        name: 'Huevo',
        priceCents: 110,
        packages: [(name: 'Maple', units: 30, priceCents: 2900)],
      ));
      final d2 = await db.watchProductDetail(id).first;
      expect(d2!.product.priceCents, 110);
      expect(d2.packages.single.priceCents, 2900);
      expect(d2.tiers, isEmpty);
    });

    test('busca sin tildes y por varias palabras', () async {
      final s = (await db.allSections()).first;
      await db.saveProduct(ProductDraft(
          sectionId: s.id, name: 'Jabón Bolívar', priceCents: 400));
      await db.saveProduct(ProductDraft(
          sectionId: s.id,
          name: 'Detergente',
          brand: 'Omo',
          presentation: '500g',
          priceCents: 1200));
      expect((await db.searchProducts('jabon').first).single.product.name,
          'Jabón Bolívar');
      expect((await db.searchProducts('omo 500').first).single.product.name,
          'Detergente');
      expect(await db.searchProducts('xyz').first, isEmpty);
    });

    test('código de barras único y búsqueda por código', () async {
      final s = (await db.allSections()).first;
      await db.saveProduct(ProductDraft(
          sectionId: s.id, name: 'Leche', barcode: '777123', priceCents: 850));
      expect((await db.findByBarcode('777123'))?.name, 'Leche');
      expect(
        () => db.saveProduct(ProductDraft(
            sectionId: s.id, name: 'Otro', barcode: '777123', priceCents: 100)),
        throwsA(isA<DbValidationException>()),
      );
    });

    test('no se elimina una sección con productos', () async {
      final s = (await db.allSections()).first;
      final id = await db.saveProduct(
          ProductDraft(sectionId: s.id, name: 'Arroz', priceCents: 900));
      expect(() => db.deleteSection(s.id), throwsA(isA<DbValidationException>()));
      await db.deleteProduct(id);
      await db.deleteSection(s.id);
      expect(await db.allSections(), hasLength(9));
    });

    test('no permite secciones con nombre repetido', () async {
      expect(
        () => db.saveSection(name: 'lácteos', icon: '🥛', color: 0),
        throwsA(isA<DbValidationException>()),
      );
    });
  });
}
