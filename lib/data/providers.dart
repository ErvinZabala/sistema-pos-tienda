import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/audit.dart';
import 'db/database.dart';
import 'db/inventory.dart';

export 'db/audit.dart';
export 'db/inventory.dart';

/// Base de datos única de la app.
final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final sectionsProvider = StreamProvider<List<SectionWithCount>>(
  (ref) => ref.watch(dbProvider).watchSections(),
);

final sectionProvider = StreamProvider.family<Section?, String>(
  (ref, id) => ref.watch(dbProvider).watchSection(id),
);

final sectionProductsProvider =
    StreamProvider.family<List<ProductListItem>, String>(
      (ref, sectionId) =>
          ref.watch(dbProvider).watchProductsInSection(sectionId),
    );

final productDetailProvider = StreamProvider.family<ProductDetail?, String>(
  (ref, id) => ref.watch(dbProvider).watchProductDetail(id),
);

/// Búsqueda: (texto, sección opcional).
final searchProvider =
    StreamProvider.family<
      List<ProductListItem>,
      ({String query, String? sectionId})
    >(
      (ref, args) => ref
          .watch(dbProvider)
          .searchProducts(args.query, sectionId: args.sectionId),
    );

// ───────────────────────── Registro de movimientos ─────────────────────────

enum AuditPeriod { today, week, month, all }

enum AuditKind {
  all,
  prices,
  stock,
  products,
  sections,
  suppliers,
  deletions,
  reverts,
}

const _kindActions = <AuditKind, Set<AuditAction>>{
  AuditKind.prices: {AuditAction.priceChanged},
  AuditKind.stock: {
    AuditAction.stockIn,
    AuditAction.stockOut,
    AuditAction.lotUpdated,
  },
  AuditKind.suppliers: {
    AuditAction.supplierCreated,
    AuditAction.supplierUpdated,
    AuditAction.supplierDeleted,
  },
  AuditKind.products: {
    AuditAction.productCreated,
    AuditAction.productUpdated,
    AuditAction.priceChanged,
    AuditAction.productDeleted,
    AuditAction.productRestored,
  },
  AuditKind.sections: {
    AuditAction.sectionCreated,
    AuditAction.sectionUpdated,
    AuditAction.sectionDeleted,
    AuditAction.sectionRestored,
  },
  AuditKind.deletions: {
    AuditAction.productDeleted,
    AuditAction.sectionDeleted,
    AuditAction.supplierDeleted,
  },
  AuditKind.reverts: {AuditAction.reverted},
};

DateTime? _since(AuditPeriod p) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return switch (p) {
    AuditPeriod.today => today,
    AuditPeriod.week => today.subtract(const Duration(days: 6)),
    AuditPeriod.month => today.subtract(const Duration(days: 29)),
    AuditPeriod.all => null,
  };
}

/// Clave del filtro: solo enums y texto, para que el proveedor no se
/// recree en cada reconstrucción.
typedef AuditFilter = ({AuditPeriod period, AuditKind kind, String? actorId});

final auditProvider = StreamProvider.family<List<AuditEntry>, AuditFilter>(
  (ref, f) => ref
      .watch(dbProvider)
      .watchAudit(
        since: _since(f.period),
        actions: _kindActions[f.kind],
        actorId: f.actorId,
      ),
);

final auditActorsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(dbProvider).auditActors(),
);

/// Todas las secciones (también eliminadas), para mostrar nombres en el registro.
final allSectionNamesProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(dbProvider);
  return db
      .select(db.sections)
      .watch()
      .map((list) => {for (final s in list) s.id: '${s.icon} ${s.name}'});
});

final priceHistoryProvider = StreamProvider.family<List<PriceChange>, String>(
  (ref, productId) => ref.watch(dbProvider).watchPriceHistory(productId),
);

final deletedProductsProvider = StreamProvider<List<Product>>(
  (ref) => ref.watch(dbProvider).watchDeletedProducts(),
);

final deletedSectionsProvider = StreamProvider<List<Section>>(
  (ref) => ref.watch(dbProvider).watchDeletedSections(),
);

// ───────────────────────── Inventario y proveedores ─────────────────────────

final lotsProvider = StreamProvider.family<List<LotView>, String>(
  (ref, productId) => ref.watch(dbProvider).watchLots(productId),
);

final lastCostProvider = StreamProvider.family<StockLot?, String>(
  (ref, productId) => ref.watch(dbProvider).watchLastCost(productId),
);

final alertsProvider = StreamProvider<StoreAlerts>(
  (ref) => ref.watch(dbProvider).watchAlerts(),
);

final suppliersProvider = StreamProvider<List<Supplier>>(
  (ref) => ref.watch(dbProvider).watchSuppliers(),
);
