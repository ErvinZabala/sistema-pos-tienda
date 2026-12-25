import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_pos_tienda/data/db/audit.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late String sectionId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sectionId = (await db.allSections()).first.id;
  });
  tearDown(() => db.close());

  Future<List<AuditEntry>> log() => db.watchAudit().first;

  Future<String> createOil({int price = 1800}) => db.saveProduct(
    ProductDraft(
      sectionId: sectionId,
      name: 'Aceite Fino 1L',
      priceCents: price,
    ),
  );

  Future<void> setPrice(String id, int price) => db.saveProduct(
    ProductDraft(
      id: id,
      sectionId: sectionId,
      name: 'Aceite Fino 1L',
      priceCents: price,
    ),
  );

  test(
    'registra creación y cambio de precio con quién y antes/después',
    () async {
      final id = await createOil();
      await setPrice(id, 1900);
      final entries = await log();
      expect(entries.map((e) => e.action), [
        AuditAction.priceChanged,
        AuditAction.productCreated,
      ]);
      expect(entries.first.actorName, 'Dueña');
      expect(decodeSnapshot(entries.first.beforeJson)!['priceCents'], 1800);
      expect(decodeSnapshot(entries.first.afterJson)!['priceCents'], 1900);
    },
  );

  test('historial de precios del producto', () async {
    final id = await createOil();
    await setPrice(id, 1900);
    await setPrice(id, 2000);
    final h = await db.watchPriceHistory(id).first;
    expect(h.map((c) => (c.fromCents, c.toCents)), [
      (1900, 2000),
      (1800, 1900),
      (null, 1800),
    ]);
  });

  test('revertir un cambio de precio vuelve al precio anterior', () async {
    final id = await createOil();
    await setPrice(id, 1900);
    await db.revert((await log()).first);
    expect((await db.productById(id))!.priceCents, 1800);

    final entries = await log();
    expect(entries.first.action, AuditAction.reverted);
    // El movimiento original queda marcado y no se puede revertir dos veces.
    final original = entries.firstWhere(
      (e) => e.action == AuditAction.priceChanged,
    );
    expect(original.revertedBy, isNotNull);
    expect(db.canRevert(original), isFalse);
  });

  test('no revierte si hubo cambios posteriores', () async {
    final id = await createOil();
    await setPrice(id, 1900);
    await setPrice(id, 2000);
    final older = (await log()).firstWhere(
      (e) =>
          e.action == AuditAction.priceChanged &&
          decodeSnapshot(e.afterJson)!['priceCents'] == 1900,
    );
    expect(() => db.revert(older), throwsA(isA<DbValidationException>()));
    expect((await db.productById(id))!.priceCents, 2000);
  });

  test('papelera: eliminar, ver, restaurar', () async {
    final id = await createOil();
    await db.deleteProduct(id);
    expect((await db.watchDeletedProducts().first).single.id, id);
    expect(await db.searchProducts('aceite').first, isEmpty);

    await db.restoreProduct(id);
    expect(await db.watchDeletedProducts().first, isEmpty);
    expect((await db.searchProducts('aceite').first).single.product.id, id);
    expect((await log()).first.action, AuditAction.productRestored);
  });

  test('revertir una eliminación restaura el producto', () async {
    final id = await createOil();
    await db.deleteProduct(id);
    await db.revert((await log()).first);
    expect((await db.productById(id))!.deletedAt, isNull);
  });

  test('no restaura un producto si su sección está eliminada', () async {
    final other = (await db.allSections())[1].id;
    final id = await db.saveProduct(
      ProductDraft(sectionId: other, name: 'Leche', priceCents: 850),
    );
    await db.deleteProduct(id);
    await db.deleteSection(other);
    expect(() => db.restoreProduct(id), throwsA(isA<DbValidationException>()));
    await db.restoreSection(other);
    await db.restoreProduct(id);
    expect((await db.productById(id))!.deletedAt, isNull);
  });

  test('secciones: renombrar y revertir', () async {
    final s = (await db.allSections()).first;
    await db.saveSection(
      id: s.id,
      name: 'Abarrotes y granos',
      icon: s.icon,
      color: s.color,
    );
    final e = (await log()).first;
    expect(e.action, AuditAction.sectionUpdated);
    await db.revert(e);
    expect((await db.sectionById(s.id))!.name, 'Abarrotes');
  });
}
