import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/text_utils.dart';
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
  ProductListItem(this.product, this.photoPath, this.sectionName);
  final Product product;
  final String? photoPath;
  final String sectionName;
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
  final double stock;
  final double? minStock;
  final String? location;

  /// Rutas relativas de las fotos, en orden (máx. 3).
  final List<String> photoPaths;
  final List<({String name, double units, int priceCents})> packages;
  final List<({double minQty, int unitPriceCents})> tiers;
}

/// Error de negocio con mensaje para mostrar al usuario.
class DbValidationException implements Exception {
  DbValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}

@DriftDatabase(tables: [
  Sections,
  Products,
  ProductPhotos,
  ProductPackages,
  PriceTiers,
  PhotoFingerprints,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'sistema_pos'));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await m.createIndex(Index('idx_products_section',
              'CREATE INDEX idx_products_section ON products (section_id)'));
          await m.createIndex(Index('idx_products_barcode',
              'CREATE INDEX idx_products_barcode ON products (barcode)'));
          await _seedSections();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(photoFingerprints);
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Secciones iniciales acordadas con la tienda.
  Future<void> _seedSections() async {
    const initial = [
      ('Abarrotes', '🍚', 0xFFFF8F00),
      ('Lácteos', '🥛', 0xFF1E88E5),
      ('Bebidas', '🥤', 0xFFE53935),
      ('Limpieza', '🧴', 0xFF00ACC1),
      ('Higiene personal', '🧼', 0xFF8E24AA),
      ('Snacks y dulces', '🍬', 0xFFD81B60),
      ('Panadería', '🍞', 0xFF8D6E63),
      ('Embutidos y congelados', '🌭', 0xFFF4511E),
      ('Condimentos', '🧂', 0xFF7CB342),
      ('Bazar / Varios', '🏠', 0xFF546E7A),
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

  // ───────────────────────── Secciones ─────────────────────────

  Stream<List<SectionWithCount>> watchSections() {
    final count = products.id.count();
    final query = select(sections).join([
      leftOuterJoin(
        products,
        products.sectionId.equalsExp(sections.id) & products.deletedAt.isNull(),
        useColumns: false,
      ),
    ])
      ..addColumns([count])
      ..where(sections.deletedAt.isNull())
      ..groupBy([sections.id])
      ..orderBy([OrderingTerm.asc(sections.sortOrder)]);
    return query.watch().map((rows) => rows
        .map((r) => SectionWithCount(r.readTable(sections), r.read(count) ?? 0))
        .toList());
  }

  Stream<Section?> watchSection(String id) =>
      (select(sections)..where((s) => s.id.equals(id))).watchSingleOrNull();

  Future<List<Section>> allSections() => (select(sections)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.sortOrder)]))
      .get();

  Future<void> saveSection({
    String? id,
    required String name,
    required String icon,
    required int color,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw DbValidationException('El nombre es obligatorio');
    final dup = await (select(sections)
          ..where((s) =>
              s.deletedAt.isNull() &
              s.name.lower().equals(trimmed.toLowerCase()) &
              (id == null ? const Constant(true) : s.id.equals(id).not())))
        .getSingleOrNull();
    if (dup != null) {
      throw DbValidationException('Ya existe una sección llamada "${dup.name}"');
    }
    if (id == null) {
      final maxOrder = sections.sortOrder.max();
      final last = await (selectOnly(sections)..addColumns([maxOrder]))
          .map((r) => r.read(maxOrder))
          .getSingle();
      await into(sections).insert(SectionsCompanion.insert(
        id: newId(),
        name: trimmed,
        icon: Value(icon),
        color: Value(color),
        sortOrder: Value((last ?? -1) + 1),
      ));
    } else {
      await (update(sections)..where((s) => s.id.equals(id))).write(
        SectionsCompanion(
          name: Value(trimmed),
          icon: Value(icon),
          color: Value(color),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  /// Solo se puede eliminar una sección vacía (para no perder productos).
  Future<void> deleteSection(String id) async {
    final count = products.id.count();
    final n = await (selectOnly(products)
          ..addColumns([count])
          ..where(products.sectionId.equals(id) & products.deletedAt.isNull()))
        .map((r) => r.read(count))
        .getSingle();
    if ((n ?? 0) > 0) {
      throw DbValidationException(
          'La sección tiene $n producto(s). Muévalos a otra sección antes de eliminarla.');
    }
    final now = DateTime.now();
    await (update(sections)..where((s) => s.id.equals(id))).write(
        SectionsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  /// Guarda el nuevo orden de las secciones (lista de ids en orden).
  Future<void> reorderSections(List<String> orderedIds) async {
    await transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(sections)..where((s) => s.id.equals(orderedIds[i])))
            .write(SectionsCompanion(
                sortOrder: Value(i), updatedAt: Value(DateTime.now())));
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
    ])
      ..where(products.deletedAt.isNull());
  }

  ProductListItem _toListItem(TypedResult r) => ProductListItem(
        r.readTable(products),
        r.readTableOrNull(productPhotos)?.localPath,
        r.readTable(sections).name,
      );

  Stream<List<ProductListItem>> watchProductsInSection(String sectionId) {
    final q = _productListQuery()
      ..where(products.sectionId.equals(sectionId))
      ..orderBy([OrderingTerm.asc(products.searchText)]);
    return q.watch().map((rows) => rows.map(_toListItem).toList());
  }

  /// Busca por palabras: "omo 500" encuentra "Detergente Omo 500g".
  /// Cada palabra debe aparecer en nombre, marca, presentación o código.
  Stream<List<ProductListItem>> searchProducts(String query,
      {String? sectionId, int limit = 60}) {
    final words =
        normalize(query).split(' ').where((w) => w.isNotEmpty).toList();
    final q = _productListQuery();
    for (final w in words) {
      q.where(products.searchText.like('%${_escapeLike(w)}%',
          escapeChar: r'\'));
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

  Stream<ProductDetail?> watchProductDetail(String id) {
    final productStream =
        (select(products)..where((p) => p.id.equals(id))).watchSingleOrNull();
    return productStream.asyncMap((p) async {
      if (p == null || p.deletedAt != null) return null;
      return ProductDetail(
        product: p,
        section: await (select(sections)..where((s) => s.id.equals(p.sectionId)))
            .getSingle(),
        photos: await (select(productPhotos)
              ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
              ..orderBy([(x) => OrderingTerm.asc(x.sortOrder)]))
            .get(),
        packages: await (select(productPackages)
              ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
              ..orderBy([(x) => OrderingTerm.asc(x.units)]))
            .get(),
        tiers: await (select(priceTiers)
              ..where((x) => x.productId.equals(id) & x.deletedAt.isNull())
              ..orderBy([(x) => OrderingTerm.asc(x.minQty)]))
            .get(),
      );
    });
  }

  /// Crea o actualiza un producto con sus fotos, presentaciones y precios
  /// por mayor, todo en una sola transacción. Devuelve el id del producto.
  Future<String> saveProduct(ProductDraft d) async {
    final name = d.name.trim();
    if (name.isEmpty) throw DbValidationException('El nombre es obligatorio');
    if (d.priceCents <= 0) {
      throw DbValidationException('El precio debe ser mayor a 0');
    }
    final barcode = _clean(d.barcode);
    if (barcode != null) {
      final other = await findByBarcode(barcode);
      if (other != null && other.id != d.id) {
        throw DbValidationException(
            'El código $barcode ya está registrado en "${other.name}"');
      }
    }

    final id = d.id ?? newId();
    final now = DateTime.now();
    final brand = _clean(d.brand);
    final presentation = _clean(d.presentation);

    await transaction(() async {
      final companion = ProductsCompanion(
        id: Value(id),
        sectionId: Value(d.sectionId),
        name: Value(name),
        brand: Value(brand),
        presentation: Value(presentation),
        barcode: Value(barcode),
        priceCents: Value(d.priceCents),
        saleUnit: Value(d.saleUnit),
        stock: Value(d.stock),
        minStock: Value(d.minStock),
        location: Value(_clean(d.location)),
        searchText: Value(buildSearchText(
            name: name,
            brand: brand,
            presentation: presentation,
            barcode: barcode)),
        updatedAt: Value(now),
      );
      if (d.id == null) {
        await into(products).insert(companion.copyWith(createdAt: Value(now)));
      } else {
        await (update(products)..where((p) => p.id.equals(id))).write(companion);
      }

      // Hijos: se marcan como borrados y se vuelven a insertar los actuales.
      // Así la sincronización futura ve exactamente qué cambió.
      final deleted = Value<DateTime?>(now);
      await (update(productPhotos)
            ..where((x) => x.productId.equals(id) & x.deletedAt.isNull()))
          .write(ProductPhotosCompanion(deletedAt: deleted, updatedAt: Value(now)));
      await (update(productPackages)
            ..where((x) => x.productId.equals(id) & x.deletedAt.isNull()))
          .write(ProductPackagesCompanion(deletedAt: deleted, updatedAt: Value(now)));
      await (update(priceTiers)
            ..where((x) => x.productId.equals(id) & x.deletedAt.isNull()))
          .write(PriceTiersCompanion(deletedAt: deleted, updatedAt: Value(now)));

      for (var i = 0; i < d.photoPaths.length && i < 3; i++) {
        await into(productPhotos).insert(ProductPhotosCompanion.insert(
            id: newId(),
            productId: id,
            localPath: d.photoPaths[i],
            sortOrder: Value(i)));
      }
      for (final p in d.packages) {
        if (p.name.trim().isEmpty || p.units <= 0 || p.priceCents <= 0) continue;
        await into(productPackages).insert(ProductPackagesCompanion.insert(
            id: newId(),
            productId: id,
            name: p.name.trim(),
            units: p.units,
            priceCents: p.priceCents));
      }
      for (final t in d.tiers) {
        if (t.minQty <= 1 || t.unitPriceCents <= 0) continue;
        await into(priceTiers).insert(PriceTiersCompanion.insert(
            id: newId(),
            productId: id,
            minQty: t.minQty,
            unitPriceCents: t.unitPriceCents));
      }
    });
    return id;
  }

  /// Envía el producto a la papelera (borrado lógico).
  Future<void> deleteProduct(String id) async {
    final now = DateTime.now();
    await (update(products)..where((p) => p.id.equals(id))).write(
        ProductsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  // ───────────────────── Huellas para reconocer por foto ─────────────────────

  /// Fotos de productos activos que todavía no tienen huella calculada.
  Future<List<({String productId, String photoPath})>> photosWithoutFingerprint() async {
    final rows = await customSelect(
      'SELECT ph.product_id AS pid, ph.local_path AS path '
      'FROM product_photos ph '
      'JOIN products p ON p.id = ph.product_id '
      'WHERE ph.deleted_at IS NULL AND p.deleted_at IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM photo_fingerprints f '
      '                WHERE f.photo_path = ph.local_path)',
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
  }) =>
      into(photoFingerprints).insert(PhotoFingerprintsCompanion.insert(
        id: newId(),
        productId: productId,
        photoPath: Value(photoPath),
        histogram: histogram,
        ocrText: Value(ocrText),
      ));

  /// Huellas de productos activos (las de fotos borradas se ignoran,
  /// salvo las "aprendidas", que no tienen foto).
  Future<List<PhotoFingerprint>> activeFingerprints() async {
    final q = select(photoFingerprints).join([
      innerJoin(products, products.id.equalsExp(photoFingerprints.productId)),
    ])
      ..where(products.deletedAt.isNull() &
          (photoFingerprints.photoPath.isNull() |
              existsQuery(select(productPhotos)
                ..where((ph) =>
                    ph.localPath.equalsExp(photoFingerprints.photoPath) &
                    ph.deletedAt.isNull()))));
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
