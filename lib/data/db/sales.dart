import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';
import 'inventory.dart';

/// Una línea del carrito: un producto suelto o una de sus presentaciones.
class SaleLine {
  const SaleLine({
    required this.product,
    this.package,
    this.tiers = const [],
    this.qty = 1,
  });
  final Product product;
  final ProductPackage? package;
  final List<PriceTier> tiers;

  /// Cuántas unidades, kilos o paquetes.
  final double qty;

  bool get isKg => package == null && product.saleUnit == SaleUnit.kg;

  /// Cuánto baja del stock, en la unidad base del producto.
  double get baseQty => qty * (package?.units ?? 1);

  /// Precio de cada uno. Suelto: aplica el precio por mayor que corresponda.
  int get unitPriceCents {
    if (package != null) return package!.priceCents;
    PriceTier? best;
    for (final t in tiers) {
      if (t.minQty <= qty && (best == null || t.minQty > best.minQty)) best = t;
    }
    return best?.unitPriceCents ?? product.priceCents;
  }

  /// Lo pesado se redondea a 10 centavos: no hay monedas más chicas.
  int get totalCents {
    final exact = unitPriceCents * qty;
    return isKg ? (exact / 10).round() * 10 : exact.round();
  }

  SaleLine withQty(double q) =>
      SaleLine(product: product, package: package, tiers: tiers, qty: q);
}

class SaleWithItems {
  SaleWithItems(this.sale, this.items);
  final Sale sale;
  final List<SaleItem> items;

  bool get voided => sale.voidedAt != null;
}

/// Ventas de un día con sus totales (las anuladas no suman).
class SalesDay {
  SalesDay(this.sales);
  final List<SaleWithItems> sales;

  Iterable<SaleWithItems> get valid => sales.where((s) => !s.voided);
  int get count => valid.length;
  int get totalCents => valid.fold(0, (a, s) => a + s.sale.totalCents);
  int totalBy(PaymentMethod m) => valid
      .where((s) => s.sale.payment == m)
      .fold(0, (a, s) => a + s.sale.totalCents);

  Iterable<SaleItem> get _items => valid.expand((s) => s.items);

  /// Ganancia de lo que tiene costo anotado.
  int get profitCents => _items
      .where((i) => i.costCents != null)
      .fold(0, (a, i) => a + i.totalCents - i.costCents!);

  /// Lo vendido sin costo anotado: su ganancia no se puede saber.
  int get withoutCostCents => _items
      .where((i) => i.costCents == null)
      .fold(0, (a, i) => a + i.totalCents);
}

extension SalesOps on AppDatabase {
  /// Registra la venta y descuenta el stock, todo o nada.
  /// Si el stock anotado no alcanza, vende igual y lo deja en cero.
  Future<String> recordSale({
    required List<SaleLine> lines,
    required PaymentMethod payment,
    int? receivedCents,
  }) => transaction(() async {
    if (lines.isEmpty) throw DbValidationException('No hay productos');
    if (lines.any((l) => l.qty <= 0)) {
      throw DbValidationException('Hay una cantidad en cero');
    }
    final total = lines.fold(0, (a, l) => a + l.totalCents);
    if (receivedCents != null && receivedCents < total) {
      throw DbValidationException('Lo que recibió no alcanza');
    }
    final saleId = newId();
    await into(sales).insert(
      SalesCompanion.insert(
        id: saleId,
        soldAt: DateTime.now(),
        sellerId: actor.id,
        sellerName: actor.name,
        totalCents: total,
        payment: payment,
        receivedCents: Value(receivedCents),
      ),
    );
    for (final l in lines) {
      final used = await consumeForSale(l.product.id, l.baseQty);
      await into(saleItems).insert(
        SaleItemsCompanion.insert(
          id: newId(),
          saleId: saleId,
          productId: l.product.id,
          productName: l.product.fullName,
          packageName: Value(l.package?.name),
          isKg: Value(l.isKg),
          qty: l.qty,
          unitPriceCents: l.unitPriceCents,
          totalCents: l.totalCents,
          costCents: Value(used.costCents),
          lotsJson: Value(jsonEncode(used.parts)),
        ),
      );
    }
    return saleId;
  });

  /// Anula la venta: devuelve al stock lo que se descontó.
  Future<void> voidSale(String saleId) => transaction(() async {
    requireEditor();
    final sale = await (select(
      sales,
    )..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (sale == null) throw DbValidationException('La venta no existe.');
    if (sale.voidedAt != null) {
      throw DbValidationException('Esta venta ya fue anulada.');
    }
    final items = await _itemsOf([saleId]);
    for (final i in items) {
      await returnToLots(i.productId, jsonDecode(i.lotsJson) as List);
    }
    final now = DateTime.now();
    await (update(sales)..where((s) => s.id.equals(saleId))).write(
      SalesCompanion(
        voidedAt: Value(now),
        voidedByName: Value(actor.name),
        updatedAt: Value(now),
      ),
    );
    await writeAudit(
      action: AuditAction.saleVoided,
      entityType: 'sale',
      entityId: saleId,
      entityName: items.length == 1
          ? items.first.productName
          : '${items.length} productos',
      after: {
        'totalCents': sale.totalCents,
        'soldAt': sale.soldAt.millisecondsSinceEpoch,
      },
    );
  });

  Future<List<SaleItem>> _itemsOf(List<String> saleIds) =>
      (select(saleItems)
            ..where((i) => i.saleId.isIn(saleIds))
            ..orderBy([(i) => OrderingTerm.asc(i.rowId)]))
          .get();

  /// Ventas del día [day], la más reciente primero.
  Stream<SalesDay> watchSalesDay(DateTime day) {
    final from = DateTime(day.year, day.month, day.day);
    final to = DateTime(day.year, day.month, day.day + 1);
    final q = select(sales)
      ..where(
        (s) =>
            s.deletedAt.isNull() &
            s.soldAt.isBiggerOrEqualValue(from) &
            s.soldAt.isSmallerThanValue(to),
      )
      ..orderBy([
        (s) => OrderingTerm.desc(s.soldAt),
        (s) => OrderingTerm.desc(s.rowId),
      ]);
    return q.watch().asyncMap((rows) async {
      final items = await _itemsOf([for (final s in rows) s.id]);
      final bySale = <String, List<SaleItem>>{};
      for (final i in items) {
        (bySale[i.saleId] ??= []).add(i);
      }
      return SalesDay([
        for (final s in rows) SaleWithItems(s, bySale[s.id] ?? const []),
      ]);
    });
  }

  Stream<SaleWithItems?> watchSale(String id) =>
      (select(
        sales,
      )..where((s) => s.id.equals(id))).watchSingleOrNull().asyncMap(
        (s) async => s == null ? null : SaleWithItems(s, await _itemsOf([id])),
      );
}
