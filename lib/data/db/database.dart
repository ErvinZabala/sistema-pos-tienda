import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/text_utils.dart';
import 'inventory.dart';
import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// Sección + cuántos productos tiene.
class SectionWithCount {
  SectionWithCount(this.section, this.productCount);
  final Section section;
  final int productCount;
}

/// Producto para listas: con su primera foto y el nombre de su sección.
class ProductListItem {
  ProductListItem(this.product, this.photoPath, this.section);
  final Product product;
  final String? photoPath;
  final Section section;
  String get sectionName => section.name;
}

/// Producto completo, para la ficha y el formulario.
class ProductDetail {
  ProductDetail({
    required this.product,
    required this.section,
    required this.photos,
    required this.packages,
    required this.tiers,
  });
  final Product product;
  final Section section;
  final List<ProductPhoto> photos;
  final List<ProductPackage> packages;
  final List<PriceTier> tiers;
}

extension ProductNames on Product {
  /// Nombre con el tamaño ("Coca-Cola 2 L"): los tamaños de un producto
  /// comparten el nombre, y sin esto no se distinguen en una lista.
  String get fullName => productFullName(name, presentation);
}

String productFullName(String name, String? size) =>
    [name, size?.trim() ?? ''].where((t) => t.isNotEmpty).join(' ');

/// Presentación tal como llega del formulario (caja, paquete, maple...).
class PackageDraft {
  const PackageDraft({
    required this.name,
    required this.units,
    required this.priceCents,
    this.barcode,
  });
  final String name;
  final double units;
  final int priceCents;
  final String? barcode;
}

/// Datos que llegan del formulario para guardar un producto.
class ProductDraft {
  ProductDraft({
    this.id,
    required this.sectionId,
    required this.name,
    this.brand,
    this.presentation,
    this.barcode,
    required this.priceCents,
    this.saleUnit = SaleUnit.unit,
    this.stock = 0,
    this.initialExpiry,
    this.minStock,
    this.location,
    this.photoPaths = const [],
    this.packages = const [],
    this.tiers = const [],
  });
  final String? id;
  final String sectionId;
  final String name;
  final String? brand;
  final String? presentation;
  final String? barcode;
  final int priceCents;
  final SaleUnit saleUnit;

  /// Stock inicial. Solo se usa al CREAR el producto (será su primer lote);
  /// después el stock cambia con entradas y salidas, no editando la ficha.
  final double stock;

  /// Vencimiento de ese primer lote.
  final DateTime? initialExpiry;
  final double? minStock;
  final String? location;

  /// Rutas relativas de las fotos, en orden (máx. 3).
  final List<String> photoPaths;
  final List<PackageDraft> packages;
  final List<({double minQty, int unitPriceCents})> tiers;
}

/// Persona que hace los cambios (para el registro de movimientos).
class Actor {
  const Actor({required this.id, required this.name, required this.role});
  final String id;
  final String name;

  /// 'owner' (Dueña), 'manager' (Encargado) o 'helper' (Ayudante).
  final String role;

  /// Cambiar productos, precios, secciones o stock, y anular ventas.
  bool get canEdit => role != 'helper';

  /// Costos, ganancias y proveedores: Dueña y Encargado, no el Ayudante.
  bool get canSeeCosts => role != 'helper';

  /// Nombre de la tienda, las cuentas y el registro de todos.
  bool get canCustomize => role == 'owner';

  /// Enviar y recibir productos por archivo.
  bool get canTransfer => role != 'helper';

  static const owner = Actor(id: 'local-owner', name: 'Dueña', role: 'owner');
}

/// Error de negocio con mensaje para mostrar al usuario.
class DbValidationException implements Exception {
  DbValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}

@DriftDatabase(
  tables: [
    Sections,
    Products,
    ProductPhotos,
    ProductPackages,
    PriceTiers,
    PhotoFingerprints,
    AuditEntries,
    Suppliers,
    StockLots,
    Sales,
    SaleItems,
    StoreSettings,
    MissedLookups,
    SyncRows,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'sistema_pos'));

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await m.createIndex(
        Index(
          'idx_products_section',
          'CREATE INDEX idx_products_section ON products (section_id)',
        ),
      );
      await m.createIndex(
        Index(
          'idx_products_barcode',
          'CREATE INDEX idx_products_barcode ON products (barcode)',
        ),
      );
      await m.createIndex(
        Index(
          'idx_audit_at',
          'CREATE INDEX idx_audit_at ON audit_entries (at)',
        ),
      );
      await m.createIndex(
        Index(
          'idx_audit_entity',
          'CREATE INDEX idx_audit_entity ON audit_entries (entity_id)',
        ),
      );
      await m.createIndex(
        Index(
          'idx_lots_product',
          'CREATE INDEX idx_lots_product ON stock_lots (product_id)',
        ),
      );
      await m.createIndex(
        Index('idx_sales_at', 'CREATE INDEX idx_sales_at ON sales (sold_at)'),
      );
      await m.createIndex(
        Index(
          'idx_sale_items_sale',
          'CREATE INDEX idx_sale_items_sale ON sale_items (sale_id)',
        ),
      );
      await _seedSections();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(photoFingerprints);
      if (from < 3) {
        await m.createTable(auditEntries);
        await m.createIndex(
          Index(
            'idx_audit_at',
            'CREATE INDEX idx_audit_at ON audit_entries (at)',
          ),
        );
        await m.createIndex(
          Index(
            'idx_audit_entity',
            'CREATE INDEX idx_audit_entity ON audit_entries (entity_id)',
          ),
        );
      }
      if (from < 6) {
        await m.createTable(sales);
        await m.createTable(saleItems);
        await m.createIndex(
          Index('idx_sales_at', 'CREATE INDEX idx_sales_at ON sales (sold_at)'),
        );
        await m.createIndex(
          Index(
            'idx_sale_items_sale',
            'CREATE INDEX idx_sale_items_sale ON sale_items (sale_id)',
          ),
        );
      }
      if (from < 5) {
        await m.addColumn(productPackages, productPackages.barcode);
      }
      if (from < 4) {
        await m.createTable(suppliers);
        await m.createTable(stockLots);
        await m.createIndex(
          Index(
            'idx_lots_product',
            'CREATE INDEX idx_lots_product ON stock_lots (product_id)',
          ),
        );
        // El stock que ya estaba cargado pasa a ser el primer lote.
        final rows = await customSelect(
          'SELECT id, stock, created_at FROM products WHERE stock > 0',
        ).get();
        for (final r in rows) {
          final qty = r.read<double>('stock');
          await into(stockLots).insert(
            StockLotsCompanion.insert(
              id: newId(),
              productId: r.read<String>('id'),
              receivedAt: r.read<DateTime>('created_at'),
              initialQty: qty,
              remainingQty: qty,
            ),
          );
        }
      }
      if (from < 7) {
        await m.addColumn(products, products.tracksStock);
        await customStatement(
          'UPDATE products SET tracks_stock = 1 WHERE EXISTS '
          '(SELECT 1 FROM stock_lots l '
          'WHERE l.product_id = products.id AND l.deleted_at IS NULL)',
        );
      }
      if (from < 8) await m.createTable(storeSettings);
      if (from < 9) {
        await m.addColumn(photoFingerprints, photoFingerprints.shape);
      }
      if (from < 10) {
        await m.createTable(missedLookups);
        await m.createTable(syncRows);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  // ───────────────────────── Personalizar ─────────────────────────

  static const maxStoreName = 40;
  static const storeNameKey = 'store_name';

  /// Ajustes propios de cada celular: no van en las copias de seguridad.
  static const deviceSettings = [
    'worker_mode',
    'account',
    'update_check',
    'last_backup',
    'sync_cursor',
    'sync_pending',
    'sync_role',
    'sync_last',
  ];

  /// Nombre propio de la tienda; null si todavía no lo pusieron.
  Stream<String?> watchStoreName() =>
      (select(storeSettings)..where((s) => s.key.equals(storeNameKey)))
          .watchSingleOrNull()
          .map((s) => s?.value);

  /// El nombre limpio, o un error si no sirve o no le toca cambiarlo.
  String checkStoreName(String name) {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (!actor.canCustomize) {
      throw DbValidationException(
        'Solo una cuenta principal puede cambiar el nombre.',
      );
    }
    if (clean.isEmpty) {
      throw DbValidationException('Escriba el nombre de la tienda');
    }
    if (clean.length > maxStoreName) {
      throw DbValidationException('El nombre es muy largo');
    }
    return clean;
  }

  Future<String?> getSetting(String key) async => (await (select(
    storeSettings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> saveSetting(String key, String value) =>
      into(storeSettings).insertOnConflictUpdate(
        StoreSettingsCompanion.insert(
          key: key,
          value: value,
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> deleteSetting(String key) =>
      (delete(storeSettings)..where((s) => s.key.equals(key))).go();

  /// Vacía la tienda de este celular (no sus ajustes). Va siempre dentro de
  /// una transacción que la vuelve a llenar.
  Future<void> clearShop() async {
    for (final t in allTables) {
      if (t == storeSettings) continue;
      await customStatement('DELETE FROM "${t.actualTableName}"');
    }
  }

  /// Avisa a todas las pantallas tras escribir sin pasar por Drift.
  void notifyAll() =>
      notifyUpdates({for (final t in allTables) TableUpdate.onTable(t)});

  /// Secciones iniciales acordadas con la tienda.
  Future<void> _seedSections() async {
    const initial = [
      ('Abarrotes', 'grain', 0xFFFF8F00),
      ('Lácteos', 'milk', 0xFF1E88E5),
      ('Bebidas', 'soda', 0xFFE53935),
      ('Limpieza', 'cleaning', 0xFF00ACC1),
      ('Higiene personal', 'soap', 0xFF8E24AA),
      ('Snacks y dulces', 'candy', 0xFFD81B60),
      ('Panadería', 'bread', 0xFF8D6E63),
      ('Embutidos y congelados', 'meat', 0xFFF4511E),
      ('Condimentos', 'spices', 0xFF7CB342),
      ('Bazar / Varios', 'home', 0xFF546E7A),
    ];
    await batch((b) {
      for (var i = 0; i < initial.length; i++) {
        final (name, icon, color) = initial[i];
        b.insert(
          sections,
          SectionsCompanion.insert(
            id: newId(),
            name: name,
            icon: Value(icon),
            color: Value(color),
            sortOrder: Value(i),
          ),
        );
      }
    });
  }

  // ───────────────────────── Quién hace los cambios ─────────────────────────

  /// Quien está usando la app: la Dueña o, en modo trabajador, el Ayudante.
  Actor actor = Actor.owner;

  /// Último freno: aunque una pantalla se olvide de esconder un botón, un
  /// Ayudante no puede cambiar nada.
  void requireEditor() {
    if (!actor.canEdit) {
      throw DbValidationException('Para hacer eso hay que poner el PIN.');
    }
  }

  /// Escribe un movimiento en el registro. Devuelve su id.
  Future<String> writeAudit({
    required AuditAction action,
    required String entityType,
    required String entityId,
    required String entityName,
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
    String? revertsId,
  }) async {
    final id = newId();
    await into(auditEntries).insert(
      AuditEntriesCompanion.insert(
        id: id,
        at: Value(DateTime.now()),
        actorId: actor.id,
        actorName: actor.name,
        actorRole: actor.role,
        action: action,
        entityType: entityType,
        entityId: entityId,
        targetName: entityName,
        beforeJson: Value(before == null ? null : jsonEncode(before)),
        afterJson: Value(after == null ? null : jsonEncode(after)),
        revertsId: Value(revertsId),
      ),
    );
    return id;
  }

  Future<Section?> sectionById(String id) =>
      (select(sections)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<Product?> productById(String id) =>
      (select(products)..where((p) => p.id.equals(id))).getSingleOrNull();

  // ───────────────────────── Secciones ─────────────────────────

  Stream<List<SectionWithCount>> watchSections() {
    final count = products.id.count();
    final query =
        select(sections).join([
            leftOuterJoin(
              products,
              products.sectionId.equalsExp(sections.id) &
                  products.deletedAt.isNull(),
              useColumns: false,
            ),
          ])
          ..addColumns([count])
          ..where(sections.deletedAt.isNull())
          ..groupBy([sections.id])
          ..orderBy([OrderingTerm.asc(sections.sortOrder)]);
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => SectionWithCount(r.readTable(sections), r.read(count) ?? 0),
          )
          .toList(),
    );
  }

  Stream<Section?> watchSection(String id) =>
      (select(sections)..where((s) => s.id.equals(id))).watchSingleOrNull();

  Future<List<Section>> allSections() =>
      (select(sections)
            ..where((s) => s.deletedAt.isNull())
            ..orderBy([(s) => OrderingTerm.asc(s.sortOrder)]))
          .get();

  Future<void> saveSection({
    /// Id para una sección nueva que viene de otro celular.
    String? newSectionId,
    String? id,
    required String name,
    required String icon,
    required int color,
  }) async {
    requireEditor();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw DbValidationException('El nombre es obligatorio');
    }
    final dup =
        await (select(sections)..where(
              (s) =>
                  s.deletedAt.isNull() &
                  s.name.lower().equals(trimmed.toLowerCase()) &
                  (id == null ? const Constant(true) : s.id.equals(id).not()),
            ))
            .getSingleOrNull();
    if (dup != null) {
      throw DbValidationException(
        'Ya existe una sección llamada "${dup.name}"',
      );
    }
    await transaction(() async {
      if (id == null) {
        final maxOrder = sections.sortOrder.max();
        final last = await (selectOnly(
          sections,
        )..addColumns([maxOrder])).map((r) => r.read(maxOrder)).getSingle();
        final sectionId = newSectionId ?? newId();
        await into(sections).insert(
          SectionsCompanion.insert(
            id: sectionId,
            name: trimmed,
            icon: Value(icon),
            color: Value(color),
            sortOrder: Value((last ?? -1) + 1),
          ),
        );
        final created = (await sectionById(sectionId))!;
        await writeAudit(
          action: AuditAction.sectionCreated,
          entityType: 'section',
          entityId: sectionId,
          entityName: trimmed,
          after: created.toJson(),
        );
      } else {
        final before = await sectionById(id);
        await (update(sections)..where((s) => s.id.equals(id))).write(
          SectionsCompanion(
            name: Value(trimmed),
            icon: Value(icon),
            color: Value(color),
            updatedAt: Value(DateTime.now()),
          ),
        );
        final after = (await sectionById(id))!;
        if (before != null &&
            (before.name != after.name ||
                before.icon != after.icon ||
                before.color != after.color)) {
          await writeAudit(
            action: AuditAction.sectionUpdated,
            entityType: 'section',
            entityId: id,
            entityName: trimmed,
            before: before.toJson(),
            after: after.toJson(),
          );
        }
      }
    });
  }

  /// Solo se puede eliminar una sección vacía (para no perder productos).
  Future<void> deleteSection(String id) async {
    requireEditor();
    final count = products.id.count();
    final n =
        await (selectOnly(products)
              ..addColumns([count])
              ..where(
                products.sectionId.equals(id) & products.deletedAt.isNull(),
              ))
            .map((r) => r.read(count))
            .getSingle();
    if ((n ?? 0) > 0) {
      throw DbValidationException(
        'La sección tiene $n producto(s). Muévalos a otra sección antes de eliminarla.',
      );
    }
    await transaction(() async {
      final before = await sectionById(id);
      final now = DateTime.now();
      await (update(sections)..where((s) => s.id.equals(id))).write(
        SectionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      if (before != null) {
        await writeAudit(
          action: AuditAction.sectionDeleted,
          entityType: 'section',
          entityId: id,
          entityName: before.name,
          before: before.toJson(),
          after: (await sectionById(id))!.toJson(),
        );
      }
    });
  }

  /// Guarda el nuevo orden de las secciones (lista de ids en orden).
  Future<void> reorderSections(List<String> orderedIds) async {
    requireEditor();
    await transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(
          sections,
        )..where((s) => s.id.equals(orderedIds[i]))).write(
          SectionsCompanion(
            sortOrder: Value(i),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }
    });
  }

  // ───────────────────────── Productos ─────────────────────────

  JoinedSelectStatement<HasResultSet, dynamic> _productListQuery() {
    return select(products).join([
      innerJoin(sections, sections.id.equalsExp(products.sectionId)),
      leftOuterJoin(
        productPhotos,
        productPhotos.productId.equalsExp(products.id) &
            productPhotos.sortOrder.equals(0) &
            productPhotos.deletedAt.isNull(),
      ),
    ])..where(products.deletedAt.isNull());
  }

  ProductListItem _toListItem(TypedResult r) => ProductListItem(
    r.readTable(products),
    r.readTableOrNull(productPhotos)?.localPath,
    r.readTable(sections),
  );

  /// Todos los tamaños de un mismo producto, del más barato al más caro.
  Stream<List<Product>> watchFamily(String name, String? brand) {
    final key = familyKey(name, brand);
    return (select(products)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.priceCents)]))
        .watch()
        .map(
          (all) => [
            for (final p in all)
              if (familyKey(p.name, p.brand) == key) p,
          ],
        );
  }

  Stream<List<ProductListItem>> watchProductsInSection(String sectionId) {
    final q = _productListQuery()
      ..where(products.sectionId.equals(sectionId))
      ..orderBy([OrderingTerm.asc(products.searchText)]);
    return q.watch().map((rows) => rows.map(_toListItem).toList());
  }

  /// Busca por palabras: "omo 500" encuentra "Detergente Omo 500g".
  /// Cada palabra debe aparecer en nombre, marca, presentación o código.
  Stream<List<ProductListItem>> searchProducts(
    String query, {
    String? sectionId,
    int limit = 60,
  }) {
    final words = normalize(query)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final q = _productListQuery();
    for (final w in words) {
      q.where(
        products.searchText.like('%${_escapeLike(w)}%', escapeChar: r'\'),
      );
    }
    if (sectionId != null) q.where(products.sectionId.equals(sectionId));
    q
      ..orderBy([OrderingTerm.asc(products.searchText)])
      ..limit(limit);
    return q.watch().map((rows) => rows.map(_toListItem).toList());
  }

  String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  Future<Product?> findByBarcode(String barcode) {
    final code = barcode.trim();
    return (select(products)
          ..where((p) => p.barcode.equals(code) & p.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
  }

  /// A quién pertenece un código: a un producto suelto o a una de sus
  /// presentaciones (la caja o el paquete).
  Future<({Product product, ProductPackage? package})?> findByAnyBarcode(
    String barcode,
  ) async {
    final product = await findByBarcode(barcode);
    if (product != null) return (product: product, package: null);
    final row =
        await (select(productPackages).join([
                innerJoin(
                  products,
                  products.id.equalsExp(productPackages.productId),
                ),
              ])
              ..where(
                productPackages.barcode.equals(barcode.trim()) &
                    productPackages.deletedAt.isNull() &
                    products.deletedAt.isNull(),
              )
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    return (
      product: row.readTable(products),
      package: row.readTable(productPackages),
    );
  }

  Stream<ProductDetail?> watchProductDetail(String id) {
    final productStream = (select(
      products,
    )..where((p) => p.id.equals(id))).watchSingleOrNull();
    return productStream.asyncMap((p) async {
      if (p == null || p.deletedAt != null) return null;
      return ProductDetail(
        product: p,
        section: await (select(
          sections,
        )..where((s) => s.id.equals(p.sectionId))).getSingle(),
        photos:
            await (select(productPhotos)
                  ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
                  ..orderBy([(x) => OrderingTerm.asc(x.sortOrder)]))
                .get(),
        packages:
            await (select(productPackages)
                  ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
                  ..orderBy([(x) => OrderingTerm.asc(x.units)]))
                .get(),
        tiers:
            await (select(priceTiers)
                  ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
                  ..orderBy([(x) => OrderingTerm.asc(x.minQty)]))
                .get(),
      );
    });
  }

  /// Crea o actualiza un producto con sus fotos, presentaciones y precios
  /// por mayor, todo en una sola transacción. Devuelve el id del producto.
  Future<String> saveProduct(ProductDraft d) async {
    requireEditor();
    final name = d.name.trim();
    if (name.isEmpty) throw DbValidationException('El nombre es obligatorio');
    if (d.priceCents <= 0) {
      throw DbValidationException('El precio debe ser mayor a 0');
    }
    final barcode = _clean(d.barcode);
    final codes = [?barcode, for (final p in d.packages) ?_clean(p.barcode)];
    for (final code in codes) {
      final other = (await findByAnyBarcode(code))?.product;
      if (other != null && other.id != d.id) {
        throw DbValidationException(
          'El código $code ya está registrado en "${other.name}"',
        );
      }
    }
    if (codes.toSet().length != codes.length) {
      throw DbValidationException(
        'La unidad y sus presentaciones no pueden tener el mismo código',
      );
    }

    final id = d.id ?? newId();
    final now = DateTime.now();
    final brand = _clean(d.brand);
    final presentation = _clean(d.presentation);

    await transaction(() async {
      final before = d.id == null ? null : await productById(id);
      final companion = ProductsCompanion(
        id: Value(id),
        sectionId: Value(d.sectionId),
        name: Value(name),
        brand: Value(brand),
        presentation: Value(presentation),
        barcode: Value(barcode),
        priceCents: Value(d.priceCents),
        saleUnit: Value(d.saleUnit),
        minStock: Value(d.minStock),
        location: Value(_clean(d.location)),
        searchText: Value(
          buildSearchText(
            name: name,
            brand: brand,
            presentation: presentation,
            barcode: barcode,
          ),
        ),
        updatedAt: Value(now),
      );
      // Un id que no existe es un producto recibido de otro celular: conserva
      // su id para reconocerlo la próxima vez.
      if (before == null) {
        await into(products).insert(companion.copyWith(createdAt: Value(now)));
      } else {
        await (update(
          products,
        )..where((p) => p.id.equals(id))).write(companion);
      }

      // Hijos: se marcan como borrados y se vuelven a insertar los actuales.
      // Así la sincronización futura ve exactamente qué cambió.
      final deleted = Value<DateTime?>(now);
      await (update(
        productPhotos,
      )..where((x) => x.productId.equals(id) & x.deletedAt.isNull())).write(
        ProductPhotosCompanion(deletedAt: deleted, updatedAt: Value(now)),
      );
      await (update(
        productPackages,
      )..where((x) => x.productId.equals(id) & x.deletedAt.isNull())).write(
        ProductPackagesCompanion(deletedAt: deleted, updatedAt: Value(now)),
      );
      await (update(
        priceTiers,
      )..where((x) => x.productId.equals(id) & x.deletedAt.isNull())).write(
        PriceTiersCompanion(deletedAt: deleted, updatedAt: Value(now)),
      );

      for (var i = 0; i < d.photoPaths.length && i < 3; i++) {
        await into(productPhotos).insert(
          ProductPhotosCompanion.insert(
            id: newId(),
            productId: id,
            localPath: d.photoPaths[i],
            sortOrder: Value(i),
          ),
        );
      }
      for (final p in d.packages) {
        if (p.name.trim().isEmpty || p.units <= 0 || p.priceCents <= 0) {
          continue;
        }
        await into(productPackages).insert(
          ProductPackagesCompanion.insert(
            id: newId(),
            productId: id,
            name: p.name.trim(),
            units: p.units,
            priceCents: p.priceCents,
            barcode: Value(_clean(p.barcode)),
          ),
        );
      }
      for (final t in d.tiers) {
        if (t.minQty <= 1 || t.unitPriceCents <= 0) continue;
        await into(priceTiers).insert(
          PriceTiersCompanion.insert(
            id: newId(),
            productId: id,
            minQty: t.minQty,
            unitPriceCents: t.unitPriceCents,
          ),
        );
      }

      final after = (await productById(id))!;
      if (before == null) {
        await writeAudit(
          action: AuditAction.productCreated,
          entityType: 'product',
          entityId: id,
          entityName: productFullName(name, d.presentation),
          after: after.toJson(),
        );
        if (d.stock > 0) {
          await receiveStock(
            productId: id,
            qty: d.stock,
            expiresAt: d.initialExpiry,
          );
        }
      } else {
        await writeAudit(
          action: before.priceCents != after.priceCents
              ? AuditAction.priceChanged
              : AuditAction.productUpdated,
          entityType: 'product',
          entityId: id,
          entityName: productFullName(name, d.presentation),
          before: before.toJson(),
          after: after.toJson(),
        );
      }
    });
    return id;
  }

  /// Envía el producto a la papelera (borrado lógico).
  Future<void> deleteProduct(String id) async {
    requireEditor();
    await transaction(() async {
      final before = await productById(id);
      final now = DateTime.now();
      await (update(products)..where((p) => p.id.equals(id))).write(
        ProductsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      if (before != null) {
        await writeAudit(
          action: AuditAction.productDeleted,
          entityType: 'product',
          entityId: id,
          entityName: before.fullName,
          before: before.toJson(),
          after: (await productById(id))!.toJson(),
        );
      }
    });
  }

  // ───────────────────── Huellas para reconocer por foto ─────────────────────

  /// Fotos de productos activos a las que les falta la huella completa.
  Future<List<({String productId, String photoPath})>>
  photosWithoutFingerprint() async {
    final rows = await customSelect(
      'SELECT ph.product_id AS pid, ph.local_path AS path '
      'FROM product_photos ph '
      'JOIN products p ON p.id = ph.product_id '
      'WHERE ph.deleted_at IS NULL AND p.deleted_at IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM photo_fingerprints f '
      "                WHERE f.photo_path = ph.local_path AND f.shape <> '')",
      readsFrom: {productPhotos, products, photoFingerprints},
    ).get();
    return [
      for (final r in rows)
        (productId: r.read<String>('pid'), photoPath: r.read<String>('path')),
    ];
  }

  Future<void> addFingerprint({
    required String productId,
    String? photoPath,
    required String histogram,
    required String ocrText,
    String shape = '',
  }) => transaction(() async {
    // Una sola huella por foto: la nueva reemplaza a la de antes.
    if (photoPath != null) {
      await (delete(photoFingerprints)..where(
            (f) =>
                f.productId.equals(productId) & f.photoPath.equals(photoPath),
          ))
          .go();
    }
    await into(photoFingerprints).insert(
      PhotoFingerprintsCompanion.insert(
        id: newId(),
        productId: productId,
        photoPath: Value(photoPath),
        histogram: histogram,
        ocrText: Value(ocrText),
        shape: Value(shape),
      ),
    );
  });

  /// Huellas de productos activos (las de fotos borradas se ignoran,
  /// salvo las "aprendidas", que no tienen foto).
  Future<List<PhotoFingerprint>> activeFingerprints() async {
    final q =
        select(photoFingerprints).join([
          innerJoin(
            products,
            products.id.equalsExp(photoFingerprints.productId),
          ),
        ])..where(
          products.deletedAt.isNull() &
              (photoFingerprints.photoPath.isNull() |
                  existsQuery(
                    select(productPhotos)..where(
                      (ph) =>
                          ph.localPath.equalsExp(photoFingerprints.photoPath) &
                          ph.deletedAt.isNull(),
                    ),
                  )),
        );
    return (await q.get()).map((r) => r.readTable(photoFingerprints)).toList();
  }

  /// Productos activos con su foto principal, para mostrar candidatos.
  Future<List<ProductListItem>> allProductItems() async =>
      (await _productListQuery().get()).map(_toListItem).toList();

  String? _clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
