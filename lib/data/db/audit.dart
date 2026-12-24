import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';
import 'inventory.dart';

/// Un cambio de precio en el historial de un producto.
class PriceChange {
  PriceChange(this.at, this.actorName, this.fromCents, this.toCents);
  final DateTime at;
  final String actorName;

  /// null = precio inicial (producto creado).
  final int? fromCents;
  final int toCents;
}

/// Las fechas se guardan en segundos: si hubo varios cambios en el mismo
/// segundo, el orden de inserción (rowid) decide cuál fue el último.
final _newestFirst = OrderingTerm(
  expression: CustomExpression<int>('rowid'),
  mode: OrderingMode.desc,
);

/// Registro de movimientos, reversiones y papelera.
extension AuditOps on AppDatabase {
  // ───────────────────────── Consultas ─────────────────────────

  Stream<List<AuditEntry>> watchAudit({
    DateTime? since,
    Set<AuditAction>? actions,
    String? actorId,
    int limit = 400,
  }) {
    final q = select(auditEntries);
    if (since != null) q.where((e) => e.at.isBiggerOrEqualValue(since));
    if (actions != null && actions.isNotEmpty) {
      q.where((e) => e.action.isIn(actions.map((a) => a.name)));
    }
    if (actorId != null) q.where((e) => e.actorId.equals(actorId));
    q
      ..orderBy([(e) => OrderingTerm.desc(e.at), (_) => _newestFirst])
      ..limit(limit);
    return q.watch();
  }

  /// Personas que aparecen en el registro (para el filtro).
  Future<List<({String id, String name})>> auditActors() async {
    final rows = await customSelect(
      'SELECT DISTINCT actor_id, actor_name FROM audit_entries ORDER BY actor_name',
      readsFrom: {auditEntries},
    ).get();
    return [
      for (final r in rows)
        (id: r.read<String>('actor_id'), name: r.read<String>('actor_name')),
    ];
  }

  /// Historial de precios de un producto, del más reciente al más antiguo.
  Stream<List<PriceChange>> watchPriceHistory(String productId) {
    final q = select(auditEntries)
      ..where((e) => e.entityId.equals(productId))
      ..orderBy([(e) => OrderingTerm.desc(e.at), (_) => _newestFirst]);
    return q.watch().map((rows) {
      final out = <PriceChange>[];
      for (final e in rows) {
        final before = decodeSnapshot(e.beforeJson);
        final after = decodeSnapshot(e.afterJson);
        final to = after?['priceCents'] as int?;
        if (to == null) continue;
        final from = before?['priceCents'] as int?;
        if (e.action == AuditAction.productCreated) {
          out.add(PriceChange(e.at, e.actorName, null, to));
        } else if (from != null && from != to) {
          out.add(PriceChange(e.at, e.actorName, from, to));
        }
      }
      return out;
    });
  }

  // ───────────────────────── Papelera ─────────────────────────

  Stream<List<Product>> watchDeletedProducts() =>
      (select(products)
            ..where((p) => p.deletedAt.isNotNull())
            ..orderBy([(p) => OrderingTerm.desc(p.deletedAt)]))
          .watch();

  Stream<List<Section>> watchDeletedSections() =>
      (select(sections)
            ..where((s) => s.deletedAt.isNotNull())
            ..orderBy([(s) => OrderingTerm.desc(s.deletedAt)]))
          .watch();

  Future<void> restoreProduct(String id) => transaction(() async {
    requireEditor();
    final p = await productById(id);
    if (p == null || p.deletedAt == null) return;
    await _checkProductCanBeActive(p);
    await _writeProductRow(p, deleted: false);
    await writeAudit(
      action: AuditAction.productRestored,
      entityType: 'product',
      entityId: id,
      entityName: p.fullName,
      before: p.toJson(),
      after: (await productById(id))!.toJson(),
    );
  });

  Future<void> restoreSection(String id) => transaction(() async {
    requireEditor();
    final s = await sectionById(id);
    if (s == null || s.deletedAt == null) return;
    await _checkSectionNameFree(s);
    await _writeSectionRow(s, deleted: false);
    await writeAudit(
      action: AuditAction.sectionRestored,
      entityType: 'section',
      entityId: id,
      entityName: s.name,
      before: s.toJson(),
      after: (await sectionById(id))!.toJson(),
    );
  });

  // ───────────────────────── Revertir ─────────────────────────

  /// Si un movimiento se puede revertir (no fue revertido y no es una
  /// reversión).
  bool canRevert(AuditEntry e) =>
      e.revertedBy == null &&
      e.action != AuditAction.reverted &&
      e.action != AuditAction.saleVoided;

  /// Deshace el movimiento [e]: deja el producto o la sección como estaba
  /// antes. Si hubo cambios posteriores, hay que revertir primero esos.
  Future<void> revert(AuditEntry e) => transaction(() async {
    requireEditor();
    if (!canRevert(e)) {
      throw DbValidationException('Este movimiento ya fue revertido.');
    }
    final Map<String, dynamic> before;
    final Map<String, dynamic> after;
    if (e.entityType == 'product') {
      final current = await productById(e.entityId);
      if (current == null) {
        throw DbValidationException('El producto ya no existe.');
      }
      _checkUnchangedSince(e, current.toJson(), _productFields);
      final target = _productTarget(e, current);
      if (target.deletedAt == null) await _checkProductCanBeActive(target);
      await _writeProductRow(target, deleted: target.deletedAt != null);
      before = current.toJson();
      after = (await productById(e.entityId))!.toJson();
    } else if (e.entityType == 'stock') {
      (before, after) = await revertStockMovement(e);
    } else if (e.entityType == 'supplier') {
      final current = await supplierById(e.entityId);
      if (current == null) {
        throw DbValidationException('El proveedor ya no existe.');
      }
      _checkUnchangedSince(e, current.toJson(), _supplierFields);
      final target = switch (e.action) {
        AuditAction.supplierCreated => current.copyWith(
          deletedAt: Value(DateTime.now()),
        ),
        _ => Supplier.fromJson(
          decodeSnapshot(e.beforeJson)!,
        ).copyWith(deletedAt: const Value(null)),
      };
      await (update(suppliers)..where((x) => x.id.equals(target.id))).write(
        target.toCompanion(false).copyWith(updatedAt: Value(DateTime.now())),
      );
      before = current.toJson();
      after = (await supplierById(e.entityId))!.toJson();
    } else {
      final current = await sectionById(e.entityId);
      if (current == null) {
        throw DbValidationException('La sección ya no existe.');
      }
      _checkUnchangedSince(e, current.toJson(), _sectionFields);
      final target = _sectionTarget(e, current);
      if (target.deletedAt == null) {
        await _checkSectionNameFree(target);
      } else {
        await _checkSectionEmpty(target.id);
      }
      await _writeSectionRow(target, deleted: target.deletedAt != null);
      before = current.toJson();
      after = (await sectionById(e.entityId))!.toJson();
    }
    final revertId = await writeAudit(
      action: AuditAction.reverted,
      entityType: e.entityType,
      entityId: e.entityId,
      entityName: e.targetName,
      before: before,
      after: after,
      revertsId: e.id,
    );
    await (update(auditEntries)..where((x) => x.id.equals(e.id))).write(
      AuditEntriesCompanion(revertedBy: Value(revertId)),
    );
  });

  static const _productFields = [
    'sectionId',
    'name',
    'brand',
    'presentation',
    'barcode',
    'priceCents',
    'saleUnit',
    'minStock',
    'location',
    'deletedAt',
  ];
  static const _supplierFields = ['name', 'phone', 'note', 'deletedAt'];
  static const _sectionFields = ['name', 'icon', 'color', 'deletedAt'];

  /// Evita pisar cambios hechos DESPUÉS del movimiento que se revierte.
  void _checkUnchangedSince(
    AuditEntry e,
    Map<String, dynamic> current,
    List<String> fields,
  ) {
    final after = decodeSnapshot(e.afterJson);
    if (after == null) return;
    for (final f in fields) {
      final a = after[f], c = current[f];
      final same = (f == 'deletedAt') ? ((a == null) == (c == null)) : a == c;
      if (!same) {
        throw DbValidationException(
          'Hubo cambios posteriores en "${e.targetName}". '
          'Revierta primero los movimientos más recientes.',
        );
      }
    }
  }

  /// Cómo debe quedar el producto al revertir.
  Product _productTarget(AuditEntry e, Product current) {
    switch (e.action) {
      case AuditAction.productCreated:
      case AuditAction.productRestored:
        return current.copyWith(deletedAt: Value(DateTime.now()));
      case AuditAction.productDeleted:
        return current.copyWith(deletedAt: const Value(null));
      default: // productUpdated / priceChanged
        final before = decodeSnapshot(e.beforeJson)!;
        // El stock no se toca: depende de los lotes, no de la ficha.
        return Product.fromJson({
          ...before,
          'stock': current.stock,
          // Los registros viejos no tienen este dato.
          'tracksStock': current.tracksStock,
        }).copyWith(deletedAt: const Value(null));
    }
  }

  Section _sectionTarget(AuditEntry e, Section current) {
    switch (e.action) {
      case AuditAction.sectionCreated:
      case AuditAction.sectionRestored:
        return current.copyWith(deletedAt: Value(DateTime.now()));
      case AuditAction.sectionDeleted:
        return current.copyWith(deletedAt: const Value(null));
      default: // sectionUpdated
        final before = decodeSnapshot(e.beforeJson)!;
        return Section.fromJson(
          before,
        ).copyWith(deletedAt: const Value(null), sortOrder: current.sortOrder);
    }
  }

  // ───────────────────────── Ayudantes ─────────────────────────

  Future<void> _writeProductRow(Product p, {required bool deleted}) async {
    final now = DateTime.now();
    await (update(products)..where((x) => x.id.equals(p.id))).write(
      p
          .toCompanion(false)
          .copyWith(
            updatedAt: Value(now),
            deletedAt: Value(deleted ? (p.deletedAt ?? now) : null),
          ),
    );
  }

  Future<void> _writeSectionRow(Section s, {required bool deleted}) async {
    final now = DateTime.now();
    await (update(sections)..where((x) => x.id.equals(s.id))).write(
      s
          .toCompanion(false)
          .copyWith(
            updatedAt: Value(now),
            deletedAt: Value(deleted ? (s.deletedAt ?? now) : null),
          ),
    );
  }

  Future<void> _checkProductCanBeActive(Product p) async {
    final section = await sectionById(p.sectionId);
    if (section == null || section.deletedAt != null) {
      throw DbValidationException(
        'La sección de "${p.name}" está eliminada. Restaure primero la sección.',
      );
    }
    final packages = await (select(
      productPackages,
    )..where((x) => x.productId.equals(p.id) & x.deletedAt.isNull())).get();
    for (final code in [?p.barcode, for (final x in packages) ?x.barcode]) {
      final other = (await findByAnyBarcode(code))?.product;
      if (other != null && other.id != p.id) {
        throw DbValidationException(
          'El código $code ahora lo usa "${other.name}".',
        );
      }
    }
  }

  Future<void> _checkSectionNameFree(Section s) async {
    final dup =
        await (select(sections)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.id.equals(s.id).not() &
                  x.name.lower().equals(s.name.toLowerCase()),
            ))
            .getSingleOrNull();
    if (dup != null) {
      throw DbValidationException(
        'Ya existe otra sección llamada "${dup.name}".',
      );
    }
  }

  Future<void> _checkSectionEmpty(String id) async {
    final n = await (select(
      products,
    )..where((p) => p.sectionId.equals(id) & p.deletedAt.isNull())).get();
    if (n.isNotEmpty) {
      throw DbValidationException(
        'La sección tiene ${n.length} producto(s); no se puede eliminar.',
      );
    }
  }
}

Map<String, dynamic>? decodeSnapshot(String? json) =>
    json == null ? null : jsonDecode(json) as Map<String, dynamic>;
