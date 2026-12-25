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

/// Lo que cada tienda personaliza (por ahora, su nombre).
class StoreSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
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

  /// Si se llevan cantidades de este producto. Se activa solo con su primera
  /// entrada; sin ella el producto tiene solo precio y nunca sale "Agotado".
  BoolColumn get tracksStock => boolean().withDefault(const Constant(false))();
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

  /// Código impreso en la caja o paquete (suele ser distinto al de la unidad).
  TextColumn get barcode => text().nullable()();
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

  /// Aspecto de la foto (ver ShapeEmbedder). Vacío: falta calcularlo.
  TextColumn get shape => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Proveedores de la tienda.
class Suppliers extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get phone => text().nullable()();

  /// Qué trae, qué días pasa, etc.
  TextColumn get note => text().nullable()();
}

/// Lotes: cada entrada de mercadería, con su vencimiento y su costo.
/// El stock de un producto es SIEMPRE la suma de `remainingQty` de sus lotes;
/// `Products.stock` guarda ese total ya calculado para que las listas sean
/// rápidas.
class StockLots extends Table with SyncColumns {
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  DateTimeColumn get receivedAt => dateTime()();

  /// Último día en que se puede vender (null = no vence o no se sabe).
  DateTimeColumn get expiresAt => dateTime().nullable()();
  RealColumn get initialQty => real()();
  RealColumn get remainingQty => real()();

  /// Lo que se pagó por TODO el lote, en centavos. Se guarda el total y no
  /// el costo por unidad para no perder centavos (30 huevos por Bs 22).
  IntColumn get totalCostCents => integer().nullable()();
}

/// Lo que alguien buscó y no estaba registrado, para agregarlo después.
class MissedLookups extends Table {
  TextColumn get id => text()();
  DateTimeColumn get at => dateTime().withDefault(currentDateAndTime)();

  /// Lo que escribió, o null si buscó con una foto.
  TextColumn get query => text().nullable()();

  /// Foto que sacó (ruta relativa).
  TextColumn get photoPath => text().nullable()();
  TextColumn get actorName => text()();

  /// Ya se registró o se descartó.
  DateTimeColumn get doneAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cómo estaba cada cosa la última vez que se igualó con la nube. Sirve para
/// saber qué falta enviar sin tener que anotarlo en cada cambio.
class SyncRows extends Table {
  TextColumn get kind => text()();
  TextColumn get id => text()();

  /// Huella del contenido ya enviado o recibido.
  TextColumn get hash => text()();

  /// Número que le puso la nube.
  IntColumn get seq => integer().withDefault(const Constant(0))();

  /// Solo en los lotes: cantidad que tenía. Se envía la diferencia, para que
  /// dos celulares vendiendo a la vez no se pisen.
  RealColumn get baseQty => real().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {kind, id};
}

enum PaymentMethod { cash, qr }

/// Ventas. Una venta anulada no se borra: queda marcada con `voidedAt`.
class Sales extends Table with SyncColumns {
  DateTimeColumn get soldAt => dateTime()();
  TextColumn get sellerId => text()();
  TextColumn get sellerName => text()();
  IntColumn get totalCents => integer()();
  TextColumn get payment => textEnum<PaymentMethod>()();

  /// Con cuánto pagó (null = justo, o pago por QR).
  IntColumn get receivedCents => integer().nullable()();
  DateTimeColumn get voidedAt => dateTime().nullable()();
  TextColumn get voidedByName => text().nullable()();
}

/// Productos de una venta. Guarda nombre y precio de ese momento, para que
/// el historial no cambie si después se edita el producto.
class SaleItems extends Table with SyncColumns {
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  TextColumn get packageName => text().nullable()();
  BoolColumn get isKg => boolean().withDefault(const Constant(false))();
  RealColumn get qty => real()();
  IntColumn get unitPriceCents => integer()();
  IntColumn get totalCents => integer()();

  /// Lo que costó esa mercadería (null si algún lote no tiene costo).
  IntColumn get costCents => integer().nullable()();

  /// De qué lotes salió, para devolverlo si se anula: [{lotId, qty}].
  TextColumn get lotsJson => text().withDefault(const Constant('[]'))();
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
  stockIn,
  stockOut,
  lotUpdated,
  supplierCreated,
  supplierUpdated,
  supplierDeleted,
  saleVoided,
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

  /// 'product', 'section', 'supplier' o 'stock' (en 'stock', `entityId` es
  /// el producto y las copias guardan el movimiento, no el producto).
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
