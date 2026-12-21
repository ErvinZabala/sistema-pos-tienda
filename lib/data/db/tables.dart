import 'package:drift/drift.dart';

/// Columnas comunes a todas las tablas sincronizables.
/// - `id`: UUID generado en el celular (permite crear datos sin internet).
/// - `deletedAt`: borrado lógico (papelera) en vez de borrar de verdad.
mixin SyncColumns on Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Secciones de la tienda (Limpieza, Lácteos, ...).
class Sections extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get icon => text().withDefault(const Constant('📦'))();
  IntColumn get color => integer().withDefault(const Constant(0xFF607D8B))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Cómo se vende la unidad base del producto.
enum SaleUnit { unit, kg }

/// Productos. Los precios se guardan en **centavos** (Bs 8,50 = 850).
/// El stock se cuenta siempre en la unidad base (huevos sueltos, kg de arroz).
class Products extends Table with SyncColumns {
  TextColumn get sectionId => text().references(Sections, #id)();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get brand => text().nullable()();
  TextColumn get presentation => text().nullable()();
  TextColumn get barcode => text().nullable()();
  IntColumn get priceCents => integer()();
  IntColumn get saleUnit =>
      intEnum<SaleUnit>().withDefault(const Constant(0))();
  RealColumn get stock => real().withDefault(const Constant(0))();
  RealColumn get minStock => real().nullable()();
  TextColumn get location => text().nullable()();

  /// Texto normalizado (minúsculas, sin tildes) para buscar rápido.
  TextColumn get searchText => text().withDefault(const Constant(''))();
}

/// Fotos de un producto (hasta 3). `localPath` es relativo a la carpeta de
/// documentos de la app; `remotePath` se usará al sincronizar con Supabase.
class ProductPhotos extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get localPath => text()();
  TextColumn get remotePath => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Presentaciones: otra forma de vender el mismo producto.
/// Ej. Huevo → "Maple (30)" = 30 unidades a Bs 27,00.
class ProductPackages extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  RealColumn get units => real()();
  IntColumn get priceCents => integer()();
}

/// Precio por mayor: desde [minQty] unidades, cada una cuesta [unitPriceCents].
/// Ej. Gaseosa: desde 6 → Bs 4,50 c/u.
class PriceTiers extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  RealColumn get minQty => real()();
  IntColumn get unitPriceCents => integer()();
}

/// "Huella" de una foto para reconocer productos por foto (sin internet):
/// - [histogram]: distribución de colores del producto (sin el fondo blanco).
/// - [ocrText]: texto leído en el envase ("OMO", "PIL", "500g"...).
/// Se calcula en el celular a partir de las fotos del producto, y también
/// se guarda cuando alguien confirma un producto al identificarlo por foto
/// (así la app "aprende").
class PhotoFingerprints extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();

  /// Foto del producto de la que salió (null si vino de una identificación).
  TextColumn get photoPath => text().nullable()();
  TextColumn get histogram => text()();
  TextColumn get ocrText => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Qué se hizo, para el registro de movimientos.
enum AuditAction {
  productCreated,
  productUpdated,
  priceChanged,
  productDeleted,
  productRestored,
  sectionCreated,
  sectionUpdated,
  sectionDeleted,
  sectionRestored,
  reverted,
}

/// Registro de movimientos: quién hizo qué, cuándo, y cómo estaba antes.
/// `beforeJson` / `afterJson` guardan una copia completa del producto o la
/// sección, para poder mostrar el cambio y revertirlo.
class AuditEntries extends Table {
  TextColumn get id => text()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();
  TextColumn get actorId => text()();
  TextColumn get actorName => text()();
  TextColumn get actorRole => text()();
  TextColumn get action => textEnum<AuditAction>()();

  /// 'product' o 'section'.
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get targetName => text().named('entity_name')();
  TextColumn get beforeJson => text().nullable()();
  TextColumn get afterJson => text().nullable()();

  /// Si este movimiento fue revertido: id del movimiento que lo revirtió.
  TextColumn get revertedBy => text().nullable()();

  /// Si este movimiento ES una reversión: id del movimiento revertido.
  TextColumn get revertsId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
