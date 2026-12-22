import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sistema_pos_tienda/data/db/audit.dart';
import 'package:sistema_pos_tienda/data/db/database.dart';
import 'package:sistema_pos_tienda/data/db/inventory.dart';
import 'package:sistema_pos_tienda/data/db/sales.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late String sectionId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sectionId = (await db.allSections()).first.id;
  });
  tearDown(() => db.close());

  /// Lata a Bs 10; caja de 24 a Bs 216; desde 6 a Bs 9,50.
  Future<ProductDetail> beer({
    double stock = 0,
    SaleUnit unit = SaleUnit.unit,
  }) async {
    final id = await db.saveProduct(
      ProductDraft(
        sectionId: sectionId,
        name: 'Cerveza',
        priceCents: 1000,
        saleUnit: unit,
        stock: stock,
        packages: const [
          PackageDraft(name: 'Caja', units: 24, priceCents: 21600),
        ],
        tiers: [(minQty: 6, unitPriceCents: 950)],
      ),
    );
    return (await db.watchProductDetail(id).first)!;
  }

  SaleLine line(ProductDetail d, double qty, {bool box = false}) => SaleLine(
    product: d.product,
    package: box ? d.packages.single : null,
    tiers: d.tiers,
    qty: qty,
  );
  Future<double> stockOf(ProductDetail d) async =>
      (await db.productById(d.product.id))!.stock;
  Future<SalesDay> today() => db.watchSalesDay(DateTime.now()).first;
  Future<String> sell(
    List<SaleLine> lines, {
    PaymentMethod payment = PaymentMethod.cash,
    int? received,
  }) => db.recordSale(lines: lines, payment: payment, receivedCents: received);
  final fails = throwsA(isA<DbValidationException>());

  test('precios: suelto, por mayor y caja', () async {
    final d = await beer();
    expect(line(d, 5).totalCents, 5000);
    expect(line(d, 6).totalCents, 5700);
    expect(line(d, 2, box: true).totalCents, 43200);
    expect(line(d, 2, box: true).baseQty, 48);
  });

  test('lo pesado se redondea a 10 centavos', () async {
    final d = await beer(unit: SaleUnit.kg);
    expect(line(d, 0.257).totalCents, 260);
  });

  test('vender descuenta latas y cajas del mismo stock', () async {
    final d = await beer(stock: 60);
    await sell([line(d, 2), line(d, 1, box: true)], received: 30000);
    expect(await stockOf(d), 34);
    final s = (await today()).sales.single;
    expect(s.sale.totalCents, 23600);
    expect(s.sale.sellerName, 'Dueña');
    expect(s.items.map((i) => i.packageName), [null, 'Caja']);
  });

  test('ganancia según el costo del lote que se vendió', () async {
    final d = await beer();
    final t = DateTime.now();
    await db.receiveStock(
      productId: d.product.id,
      qty: 2,
      totalCostCents: 1400,
      expiresAt: DateTime(t.year, t.month, t.day + 3),
    );
    await db.receiveStock(
      productId: d.product.id,
      qty: 10,
      totalCostCents: 8000,
    );
    await sell([line(d, 3)]);
    final day = await today();
    expect(day.profitCents, 3000 - (1400 + 800));
    expect(day.withoutCostCents, 0);
  });

  test('sin costo anotado no inventa la ganancia', () async {
    final d = await beer(stock: 5);
    await sell([line(d, 1)]);
    final day = await today();
    expect((day.profitCents, day.withoutCostCents), (0, 1000));
  });

  test('vende aunque el stock no alcance y lo deja en cero', () async {
    final d = await beer(stock: 3);
    final id = await sell([line(d, 5)]);
    expect(await stockOf(d), 0);
    await db.voidSale(id);
    expect(await stockOf(d), 3); // devuelve solo lo que descontó
  });

  test('anular: devuelve stock, no suma y queda registrado', () async {
    final d = await beer(stock: 10);
    final id = await sell([line(d, 4)]);
    await sell([line(d, 1)], payment: PaymentMethod.qr);
    await db.voidSale(id);
    expect(await stockOf(d), 9);
    final day = await today();
    expect(day.sales, hasLength(2));
    expect((day.count, day.totalCents), (1, 1000));
    expect(day.totalBy(PaymentMethod.qr), 1000);
    expect(day.totalBy(PaymentMethod.cash), 0);
    final log = (await db.watchAudit().first).first;
    expect(log.action, AuditAction.saleVoided);
    expect(db.canRevert(log), isFalse);
    await expectLater(db.voidSale(id), fails);
    expect(await stockOf(d), 9);
  });

  test('anular funciona aunque el producto esté en la papelera', () async {
    final d = await beer(stock: 10);
    final id = await sell([line(d, 4)]);
    await db.deleteProduct(d.product.id);
    await db.voidSale(id);
    expect(await stockOf(d), 10);
  });

  test('si algo falla no queda nada a medias', () async {
    final d = await beer(stock: 10);
    await expectLater(sell([line(d, 2)], received: 1500), fails);
    await expectLater(sell([]), fails);
    await expectLater(sell([line(d, 1), line(d, 0)]), fails);
    expect(await stockOf(d), 10);
    expect((await today()).sales, isEmpty);
  });

  test('el historial conserva el precio de ese momento', () async {
    final d = await beer(stock: 10);
    await sell([line(d, 1)]);
    await db.saveProduct(
      ProductDraft(
        id: d.product.id,
        sectionId: sectionId,
        name: 'Otro nombre',
        priceCents: 5000,
      ),
    );
    final i = (await today()).sales.single.items.single;
    expect((i.productName, i.unitPriceCents), ('Cerveza', 1000));
  });
}
