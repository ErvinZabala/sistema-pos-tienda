import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_pos_tienda/data/db/audit.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/db/inventory.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late String sectionId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sectionId = (await db.allSections()).first.id;
  });
  tearDown(() => db.close());

  DateTime inDays(int n) {
    final t = DateTime.now();
    return DateTime(t.year, t.month, t.day + n);
  }

  Future<String> product({
    double stock = 0,
    double? min,
    String name = 'Leche PIL',
  }) => db.saveProduct(
    ProductDraft(
      sectionId: sectionId,
      name: name,
      priceCents: 800,
      stock: stock,
      minStock: min,
    ),
  );

  Future<double> stockOf(String id) async => (await db.productById(id))!.stock;
  Future<AuditEntry> last() async => (await db.watchAudit().first).first;
  final fails = throwsA(isA<DbValidationException>());

  test('el stock inicial crea el primer lote', () async {
    final id = await product(stock: 12);
    expect(await stockOf(id), 12);
    expect((await db.watchLots(id).first).single.lot.remainingQty, 12);
  });

  test('editar la ficha no cambia el stock', () async {
    final id = await product(stock: 12);
    await db.saveProduct(
      ProductDraft(
        id: id,
        sectionId: sectionId,
        name: 'Leche PIL',
        priceCents: 850,
      ),
    );
    expect(await stockOf(id), 12);
  });

  test('se gasta primero lo que vence antes; sin fecha va al final', () async {
    final id = await product(stock: 5); // sin vencimiento
    await db.receiveStock(productId: id, qty: 10, expiresAt: inDays(40));
    await db.receiveStock(productId: id, qty: 4, expiresAt: inDays(5));
    await db.removeStock(productId: id, qty: 6, reason: 'Dañado');
    expect(await stockOf(id), 13);
    final lots = await db.watchLots(id).first;
    expect(lots.map((l) => l.lot.remainingQty), [8, 5]);
    expect(lots.first.lot.expiresAt, inDays(40));
  });

  test('no deja sacar más de lo que hay', () async {
    final id = await product(stock: 3);
    await expectLater(
      db.removeStock(productId: id, qty: 4, reason: 'Vencido'),
      fails,
    );
    expect(await stockOf(id), 3);
  });

  test('dar de baja un lote específico', () async {
    final id = await product(stock: 5);
    final lot = await db.receiveStock(
      productId: id,
      qty: 4,
      expiresAt: inDays(-1),
    );
    await expectLater(
      db.removeStock(productId: id, qty: 5, reason: 'Vencido', lotId: lot),
      fails,
    );
    await db.removeStock(productId: id, qty: 4, reason: 'Vencido', lotId: lot);
    expect(await stockOf(id), 5);
    expect((await db.lotById(lot))!.remainingQty, 0);
  });

  test('kilos: sin restos de decimales', () async {
    final id = await product(stock: 0.3);
    await db.removeStock(productId: id, qty: 0.1, reason: 'Otro');
    await db.removeStock(productId: id, qty: 0.1, reason: 'Otro');
    expect(await stockOf(id), 0.1);
    await db.removeStock(productId: id, qty: 0.1, reason: 'Otro');
    expect(await db.watchLots(id).first, isEmpty);
  });

  test('conteo sube y baja el stock', () async {
    final id = await product(stock: 10);
    await db.setCountedStock(id, 7);
    expect(await stockOf(id), 7);
    await db.setCountedStock(id, 9);
    expect(await stockOf(id), 9);
  });

  test('revertir una salida devuelve las unidades a sus lotes', () async {
    final id = await product(stock: 5);
    await db.receiveStock(productId: id, qty: 4, expiresAt: inDays(5));
    await db.removeStock(productId: id, qty: 6, reason: 'Dañado');
    await db.revert(await last());
    expect(await stockOf(id), 9);
    expect((await db.watchLots(id).first).map((l) => l.lot.remainingQty), [
      4,
      5,
    ]);
  });

  test('revertir una entrada, solo si no se tocó el lote', () async {
    final id = await product();
    await db.receiveStock(productId: id, qty: 4);
    final entry = await last();
    await db.removeStock(productId: id, qty: 1, reason: 'Dañado');
    final exit = await last();
    await expectLater(db.revert(entry), fails);
    await db.revert(exit);
    await db.revert(entry);
    expect(await stockOf(id), 0);
  });

  test('revertir un precio no toca el stock aunque haya cambiado', () async {
    final id = await product(stock: 10);
    await db.saveProduct(
      ProductDraft(
        id: id,
        sectionId: sectionId,
        name: 'Leche PIL',
        priceCents: 900,
      ),
    );
    final price = await last();
    await db.removeStock(productId: id, qty: 3, reason: 'Dañado');
    await db.revert(price);
    final p = (await db.productById(id))!;
    expect((p.priceCents, p.stock), (800, 7));
  });

  test('revertir vacía los campos que antes estaban vacíos', () async {
    final id = await product();
    await db.saveProduct(
      ProductDraft(
        id: id,
        sectionId: sectionId,
        name: 'Leche PIL',
        priceCents: 800,
        location: 'Estante 2',
      ),
    );
    await db.revert(await last());
    expect((await db.productById(id))!.location, isNull);
  });

  test('cambiar vencimiento de un lote y revertir', () async {
    final id = await product(stock: 5);
    final lot = (await db.watchLots(id).first).single.lot.id;
    await db.setLotExpiry(lot, inDays(10));
    expect((await db.lotById(lot))!.expiresAt, inDays(10));
    await db.revert(await last());
    expect((await db.lotById(lot))!.expiresAt, isNull);
  });

  test('alertas: vencido, hoy, por vencer, stock bajo y agotado', () async {
    final milk = await product(name: 'Leche');
    for (final d in [-2, 0, 30, 31]) {
      await db.receiveStock(productId: milk, qty: 1, expiresAt: inDays(d));
    }
    await product(name: 'Aceite', stock: 2, min: 3);
    final bread = await product(name: 'Pan', stock: 1);
    await db.removeStock(productId: bread, qty: 1, reason: 'Vencido');
    await product(name: 'Solo precio'); // nunca se controló su stock

    final a = await db.watchAlerts().first;
    expect(a.expiring.map((e) => e.daysLeft), [-2, 0, 30]);
    expect(a.low.map((p) => p.name), ['Aceite']);
    expect(a.out.map((p) => p.name), ['Pan']);

    await db.deleteProduct(milk);
    expect((await db.watchAlerts().first).expiring, isEmpty);
  });

  test('costo por unidad sin perder centavos', () async {
    final id = await product();
    await db.receiveStock(productId: id, qty: 30, totalCostCents: 2200);
    final l = (await db.watchLots(id).first).single;
    expect(l.unitCostCents, closeTo(73.33, 0.01));
    expect((await db.watchLastCost(id).first)!.totalCostCents, 2200);
  });

  test('proveedores: guardar, no repetir, eliminar y revertir', () async {
    final id = await db.saveSupplier(name: 'PIL Andina', phone: '70000000');
    await expectLater(db.saveSupplier(name: 'pil andina'), fails);
    final p = await product();
    await db.receiveStock(productId: p, qty: 2, supplierId: id);
    expect((await db.watchLots(p).first).single.supplierName, 'PIL Andina');
    await db.deleteSupplier(id);
    expect(await db.watchSuppliers().first, isEmpty);
    await db.revert(await last());
    expect((await db.watchSuppliers().first).single.phone, '70000000');
  });

  test('actualizar desde la versión 3 conserva el stock como lote', () async {
    final dir = await Directory.systemTemp.createTemp('pos_mig');
    final file = File('${dir.path}/test.sqlite');
    var d = AppDatabase(NativeDatabase(file));
    final section = (await d.allSections()).first.id;
    final id = await d.saveProduct(
      ProductDraft(
        sectionId: section,
        name: 'Arroz',
        priceCents: 700,
        stock: 12.5,
      ),
    );
    // Dejar el archivo como lo tenía la versión anterior de la app.
    await d.customStatement('ALTER TABLE photo_fingerprints DROP COLUMN shape');
    await d.customStatement('DROP TABLE store_settings');
    await d.customStatement('DROP TABLE sale_items');
    await d.customStatement('DROP TABLE sales');
    await d.customStatement('DROP TABLE stock_lots');
    await d.customStatement('DROP TABLE suppliers');
    await d.customStatement('ALTER TABLE product_packages DROP COLUMN barcode');
    await d.customStatement('ALTER TABLE products DROP COLUMN tracks_stock');
    await d.customStatement('PRAGMA user_version = 3');
    await d.close();

    d = AppDatabase(NativeDatabase(file));
    expect((await d.productById(id))!.stock, 12.5);
    expect((await d.productById(id))!.tracksStock, isTrue);
    await d.saveSetting(
      AppDatabase.storeNameKey,
      d.checkStoreName('  Doña   Rosa '),
    );
    expect(await d.watchStoreName().first, 'Doña Rosa');
    expect((await d.watchLots(id).first).single.lot.remainingQty, 12.5);
    await d.removeStock(productId: id, qty: 2.5, reason: 'Otro');
    expect((await d.productById(id))!.stock, 10);
    await d.close();
    await dir.delete(recursive: true);
  });

  test('lata y caja con códigos distintos llevan al mismo producto', () async {
    Future<String> beer(String name, String code, List<PackageDraft> packs) =>
        db.saveProduct(
          ProductDraft(
            sectionId: sectionId,
            name: name,
            priceCents: 1000,
            barcode: code,
            packages: packs,
          ),
        );
    const box = PackageDraft(
      name: 'Caja',
      units: 24,
      priceCents: 21600,
      barcode: '222',
    );
    final id = await beer('Cerveza lata chica', '111', [box]);
    final unit = (await db.findByAnyBarcode('111'))!;
    expect((unit.product.id, unit.package), (id, null));
    final pack = (await db.findByAnyBarcode('222'))!;
    expect((pack.product.id, pack.package!.priceCents), (id, 21600));

    // Otra medida es otro producto y no puede repetir ninguno de los códigos.
    await expectLater(beer('Cerveza lata grande', '222', []), fails);
    await expectLater(beer('Cerveza lata grande', '333', [box]), fails);
    await expectLater(beer('Cerveza', '222', [box]), fails);
    await beer('Cerveza lata grande', '333', []);

    // En la papelera libera sus códigos y no vuelve si otro los tomó.
    await db.deleteProduct(id);
    expect(await db.findByAnyBarcode('222'), isNull);
    await beer('Otra', '222', []);
    await expectLater(db.restoreProduct(id), fails);
  });
}
