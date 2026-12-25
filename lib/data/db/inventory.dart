import 'package:drift/drift.dart';

import 'audit.dart';
import 'database.dart';

/// Lote con el nombre de su proveedor, para mostrar en la ficha.
class LotView {
  LotView(this.lot, this.supplierName);
  final StockLot lot;
  final String? supplierName;

  /// Costo por unidad en centavos (null si no se anotó).
  double? get unitCostCents =>
      lot.totalCostCents == null ? null : lot.totalCostCents! / lot.initialQty;
}

/// Lote por vencer o vencido, con su producto.
class ExpiryAlert {
  ExpiryAlert(this.product, this.lot, this.daysLeft);
  final Product product;
  final StockLot lot;

  /// 0 = vence hoy (todavía se puede vender); negativo = ya venció.
  final int daysLeft;
}

class StoreAlerts {
  StoreAlerts({required this.expiring, required this.low, required this.out});

  /// Vencidos y los que vencen en 30 días o menos, el más urgente primero.
  final List<ExpiryAlert> expiring;
  final List<Product> low;
  final List<Product> out;

  int get total => expiring.length + low.length + out.length;
}

/// Días de calendario entre hoy y [date], sin que influya la hora.
int daysUntil(DateTime date, {DateTime? now}) {
  final n = now ?? DateTime.now();
  return DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

/// Evita restos como 0,30000000000000004 al sumar kilos.
double _round(double v) => (v * 1000).round() / 1000;

extension InventoryOps on AppDatabase {
  // ───────────────────────── Consultas ─────────────────────────

  Future<StockLot?> lotById(String id) =>
      (select(stockLots)..where((l) => l.id.equals(id))).getSingleOrNull();

  /// Orden en que se gastan los lotes: primero el que vence antes; los que
  /// no vencen van al final, del más antiguo al más nuevo.
  List<OrderingTerm> get _useOrder => [
    OrderingTerm(expression: stockLots.expiresAt.isNull()),
    OrderingTerm.asc(stockLots.expiresAt),
    OrderingTerm.asc(stockLots.receivedAt),
    OrderingTerm.asc(stockLots.rowId),
  ];

  Expression<bool> _available(String productId) =>
      stockLots.productId.equals(productId) &
      stockLots.deletedAt.isNull() &
      stockLots.remainingQty.isBiggerThanValue(0);

  /// Lotes con existencias, en el orden en que se gastan.
  Stream<List<LotView>> watchLots(String productId) {
    final q =
        select(stockLots).join([
            leftOuterJoin(
              suppliers,
              suppliers.id.equalsExp(stockLots.supplierId),
            ),
          ])
          ..where(_available(productId))
          ..orderBy(_useOrder);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          LotView(r.readTable(stockLots), r.readTableOrNull(suppliers)?.name),
      ],
    );
  }

  /// Última compra con costo anotado (aunque ya se haya terminado).
  Stream<StockLot?> watchLastCost(String productId) =>
      (select(stockLots)
            ..where(
              (l) =>
                  l.productId.equals(productId) &
                  l.deletedAt.isNull() &
                  l.totalCostCents.isNotNull(),
            )
            ..orderBy([
              (l) => OrderingTerm.desc(l.receivedAt),
              (l) => OrderingTerm.desc(l.rowId),
            ])
            ..limit(1))
          .watchSingleOrNull();

  Stream<StoreAlerts> watchAlerts() {
    // Lo cargado "solo con precio" no avisa: no se llevan sus cantidades.
    final q = customSelect(
      'SELECT p.id FROM products p WHERE p.deleted_at IS NULL'
      ' AND p.tracks_stock = 1 AND ('
      '  (p.min_stock IS NOT NULL AND p.stock <= p.min_stock)'
      '  OR p.stock <= 0'
      '  OR EXISTS (SELECT 1 FROM stock_lots l WHERE l.product_id = p.id'
      '      AND l.deleted_at IS NULL AND l.remaining_qty > 0'
      '      AND l.expires_at IS NOT NULL))',
      readsFrom: {products, stockLots},
    );
    return q.watch().asyncMap((rows) async {
      final ids = [for (final r in rows) r.read<String>('id')];
      final ps =
          await (select(products)
                ..where((p) => p.id.isIn(ids))
                ..orderBy([(p) => OrderingTerm.asc(p.searchText)]))
              .get();
      final byId = {for (final p in ps) p.id: p};
      final lots =
          await (select(stockLots)..where(
                (l) =>
                    l.productId.isIn(ids) &
                    l.deletedAt.isNull() &
                    l.remainingQty.isBiggerThanValue(0) &
                    l.expiresAt.isNotNull(),
              ))
              .get();
      final expiring = [
        for (final l in lots)
          if (byId[l.productId] case final p?)
            if (daysUntil(l.expiresAt!) case final d when d <= 30)
              ExpiryAlert(p, l, d),
      ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
      return StoreAlerts(
        expiring: expiring,
        out: [
          for (final p in ps)
            if (p.stock <= 0) p,
        ],
        low: [
          for (final p in ps)
            if (p.stock > 0 && p.minStock != null && p.stock <= p.minStock!) p,
        ],
      );
    });
  }

  // ───────────────────────── Entradas y salidas ─────────────────────────

  /// Vuelve a calcular el stock del producto sumando sus lotes.
  Future<double> refreshStock(String productId) async {
    final sum = stockLots.remainingQty.sum();
    final total =
        await (selectOnly(stockLots)
              ..addColumns([sum])
              ..where(_available(productId)))
            .map((r) => r.read(sum))
            .getSingle();
    final stock = _round(total ?? 0);
    final anyLot =
        await (select(stockLots)
              ..where(
                (l) => l.productId.equals(productId) & l.deletedAt.isNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    await (update(products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(
        // Sin tocar updatedAt: vender no es cambiar la ficha.
        stock: Value(stock),
        tracksStock: Value(anyLot != null),
      ),
    );
    return stock;
  }

  Future<Product> _activeProduct(String id) async {
    final p = await productById(id);
    if (p == null || p.deletedAt != null) {
      throw DbValidationException('El producto ya no existe.');
    }
    return p;
  }

  /// Entrada de mercadería: crea un lote. Devuelve su id.
  Future<String> receiveStock({
    required String productId,
    required double qty,
    int? totalCostCents,
    DateTime? expiresAt,
    DateTime? receivedAt,
    String? supplierId,
    String? reason,
  }) => transaction(() async {
    requireEditor();
    final q = _round(qty);
    if (q <= 0) throw DbValidationException('La cantidad debe ser mayor a 0');
    final p = await _activeProduct(productId);
    final lotId = newId();
    await into(stockLots).insert(
      StockLotsCompanion.insert(
        id: lotId,
        productId: productId,
        supplierId: Value(supplierId),
        receivedAt: receivedAt ?? DateTime.now(),
        expiresAt: Value(expiresAt),
        initialQty: q,
        remainingQty: q,
        totalCostCents: Value(totalCostCents),
      ),
    );
    final stock = await refreshStock(productId);
    final supplier = supplierId == null ? null : await supplierById(supplierId);
    await writeAudit(
      action: AuditAction.stockIn,
      entityType: 'stock',
      entityId: productId,
      entityName: p.fullName,
      before: {'stock': p.stock},
      after: {
        'stock': stock,
        'qty': q,
        'lotId': lotId,
        'totalCostCents': totalCostCents,
        'expiresAt': expiresAt?.millisecondsSinceEpoch,
        'supplier': supplier?.name,
        'reason': reason,
      },
    );
    return lotId;
  });

  /// Saca [qty] del stock. Sin [lotId] gasta primero lo que vence antes.
  Future<void> removeStock({
    required String productId,
    required double qty,
    required String reason,
    String? lotId,
  }) => transaction(() async {
    requireEditor();
    final q = _round(qty);
    if (q <= 0) throw DbValidationException('La cantidad debe ser mayor a 0');
    final p = await _activeProduct(productId);
    final query = select(stockLots)..where((_) => _available(productId));
    if (lotId != null) query.where((l) => l.id.equals(lotId));
    query.orderBy([for (final o in _useOrder) (_) => o]);
    final lots = await query.get();
    final have = _round(lots.fold(0, (s, l) => s + l.remainingQty));
    if (q > have) {
      throw DbValidationException(
        lotId == null
            ? 'Solo hay ${_plain(have)} en stock.'
            : 'En ese lote solo quedan ${_plain(have)}.',
      );
    }

    final parts = await _takeFrom(lots, q);
    final stock = await refreshStock(productId);
    await writeAudit(
      action: AuditAction.stockOut,
      entityType: 'stock',
      entityId: productId,
      entityName: p.fullName,
      before: {'stock': p.stock},
      after: {'stock': stock, 'qty': q, 'reason': reason, 'parts': parts},
    );
  });

  /// Descuenta [qty] de [lots] en orden. Devuelve cuánto salió de cada uno.
  Future<List<Map<String, dynamic>>> _takeFrom(
    List<StockLot> lots,
    double qty,
  ) async {
    var left = qty;
    final parts = <Map<String, dynamic>>[];
    for (final l in lots) {
      if (left <= 0) break;
      final take = left < l.remainingQty ? left : l.remainingQty;
      await _setRemaining(l.id, l.remainingQty - take);
      parts.add({'lotId': l.id, 'qty': take});
      left = _round(left - take);
    }
    return parts;
  }

  /// Descuenta una venta. Si no alcanza, saca lo que haya: el producto ya
  /// está en manos del cliente aunque el stock anotado diga otra cosa.
  /// El costo es null si falta el de algún lote o si no alcanzó el stock.
  Future<({List<Map<String, dynamic>> parts, int? costCents})> consumeForSale(
    String productId,
    double qty,
  ) async {
    final q = _round(qty);
    final query = select(stockLots)
      ..where((_) => _available(productId))
      ..orderBy([for (final o in _useOrder) (_) => o]);
    final lots = await query.get();
    final parts = await _takeFrom(lots, q);
    await refreshStock(productId);

    final byId = {for (final l in lots) l.id: l};
    var taken = 0.0, cost = 0.0;
    var known = true;
    for (final part in parts) {
      final lot = byId[part['lotId']]!;
      final n = part['qty'] as double;
      taken += n;
      if (lot.totalCostCents == null) {
        known = false;
      } else {
        cost += lot.totalCostCents! * n / lot.initialQty;
      }
    }
    known = known && _round(taken) == q;
    return (parts: parts, costCents: known ? cost.round() : null);
  }

  /// Devuelve a sus lotes lo que se había sacado.
  Future<void> returnToLots(String productId, List<dynamic> parts) async {
    for (final part in parts.cast<Map>()) {
      final lot = await lotById(part['lotId'] as String);
      if (lot == null || lot.deletedAt != null) {
        throw DbValidationException('Uno de los lotes ya no existe.');
      }
      await _setRemaining(
        lot.id,
        lot.remainingQty + (part['qty'] as num).toDouble(),
      );
    }
    await refreshStock(productId);
  }

  /// Conteo: deja el stock en lo que realmente hay en el estante.
  Future<void> setCountedStock(String productId, double counted) =>
      transaction(() async {
        requireEditor();
        final p = await _activeProduct(productId);
        final diff = _round(counted - p.stock);
        if (diff == 0) return;
        const reason = 'Conteo';
        if (diff > 0) {
          await receiveStock(productId: productId, qty: diff, reason: reason);
        } else {
          await removeStock(productId: productId, qty: -diff, reason: reason);
        }
      });

  Future<void> setLotExpiry(String lotId, DateTime? expiresAt) => transaction(
    () async {
      requireEditor();
      final l = await lotById(lotId);
      if (l == null || l.expiresAt == expiresAt) return;
      final p = await _activeProduct(l.productId);
      await _writeExpiry(lotId, expiresAt);
      await writeAudit(
        action: AuditAction.lotUpdated,
        entityType: 'stock',
        entityId: l.productId,
        entityName: p.fullName,
        before: {'expiresAt': l.expiresAt?.millisecondsSinceEpoch},
        after: {'expiresAt': expiresAt?.millisecondsSinceEpoch, 'lotId': lotId},
      );
    },
  );

  Future<void> _setRemaining(String lotId, double qty) =>
      (update(stockLots)..where((l) => l.id.equals(lotId))).write(
        StockLotsCompanion(
          remainingQty: Value(_round(qty)),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> _writeExpiry(String lotId, DateTime? d) =>
      (update(stockLots)..where((l) => l.id.equals(lotId))).write(
        StockLotsCompanion(
          expiresAt: Value(d),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// Deshace una entrada, una salida o un cambio de vencimiento.
  /// Devuelve (antes, después) para el registro.
  Future<(Map<String, dynamic>, Map<String, dynamic>)> revertStockMovement(
    AuditEntry e,
  ) async {
    final p = await _activeProduct(e.entityId);
    final after = decodeSnapshot(e.afterJson)!;

    if (e.action == AuditAction.lotUpdated) {
      final lot = await lotById(after['lotId'] as String);
      if (lot == null || lot.deletedAt != null) {
        throw DbValidationException('Ese lote ya no existe.');
      }
      if (lot.expiresAt?.millisecondsSinceEpoch != after['expiresAt']) {
        throw DbValidationException(
          'El vencimiento se cambió después. Revierta primero el más reciente.',
        );
      }
      final old = decodeSnapshot(e.beforeJson)!['expiresAt'] as int?;
      await _writeExpiry(
        lot.id,
        old == null ? null : DateTime.fromMillisecondsSinceEpoch(old),
      );
      return ({'expiresAt': after['expiresAt']}, {'expiresAt': old});
    }

    if (e.action == AuditAction.stockIn) {
      final lot = await lotById(after['lotId'] as String);
      if (lot == null || lot.deletedAt != null) {
        throw DbValidationException('Ese lote ya no existe.');
      }
      if (lot.remainingQty != lot.initialQty) {
        throw DbValidationException(
          'Ya se sacaron productos de ese lote; no se puede quitar la entrada. '
          'Use "Ajustar stock".',
        );
      }
      final now = DateTime.now();
      await (update(stockLots)..where((l) => l.id.equals(lot.id))).write(
        StockLotsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    } else {
      await returnToLots(e.entityId, after['parts'] as List);
    }
    final stock = await refreshStock(e.entityId);
    return ({'stock': p.stock}, {'stock': stock});
  }

  // ───────────────────────── Proveedores ─────────────────────────

  Future<Supplier?> supplierById(String id) =>
      (select(suppliers)..where((s) => s.id.equals(id))).getSingleOrNull();

  Stream<List<Supplier>> watchSuppliers() =>
      (select(suppliers)
            ..where((s) => s.deletedAt.isNull())
            ..orderBy([(s) => OrderingTerm.asc(s.name.lower())]))
          .watch();

  Future<String> saveSupplier({
    String? id,
    required String name,
    String? phone,
    String? note,
  }) => transaction(() async {
    requireEditor();
    String? clean(String? s) =>
        (s == null || s.trim().isEmpty) ? null : s.trim();
    final n = name.trim();
    if (n.isEmpty) throw DbValidationException('El nombre es obligatorio');
    final dup = (await watchSuppliers().first).where(
      (s) => s.id != id && s.name.toLowerCase() == n.toLowerCase(),
    );
    if (dup.isNotEmpty) {
      throw DbValidationException('Ya existe el proveedor "${dup.first.name}"');
    }
    final before = id == null ? null : await supplierById(id);
    final sid = id ?? newId();
    if (before == null) {
      await into(suppliers).insert(
        SuppliersCompanion.insert(
          id: sid,
          name: n,
          phone: Value(clean(phone)),
          note: Value(clean(note)),
        ),
      );
    } else {
      await (update(suppliers)..where((s) => s.id.equals(sid))).write(
        SuppliersCompanion(
          name: Value(n),
          phone: Value(clean(phone)),
          note: Value(clean(note)),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
    final after = (await supplierById(sid))!;
    if (before == null ||
        before.name != after.name ||
        before.phone != after.phone ||
        before.note != after.note) {
      await writeAudit(
        action: before == null
            ? AuditAction.supplierCreated
            : AuditAction.supplierUpdated,
        entityType: 'supplier',
        entityId: sid,
        entityName: n,
        before: before?.toJson(),
        after: after.toJson(),
      );
    }
    return sid;
  });

  Future<void> deleteSupplier(String id) => transaction(() async {
    requireEditor();
    final before = await supplierById(id);
    if (before == null || before.deletedAt != null) return;
    final now = DateTime.now();
    await (update(suppliers)..where((s) => s.id.equals(id))).write(
      SuppliersCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await writeAudit(
      action: AuditAction.supplierDeleted,
      entityType: 'supplier',
      entityId: id,
      entityName: before.name,
      before: before.toJson(),
      after: (await supplierById(id))!.toJson(),
    );
  });
}

String _plain(double v) => v == v.roundToDouble()
    ? v.toInt().toString()
    : v.toString().replaceAll('.', ',');
