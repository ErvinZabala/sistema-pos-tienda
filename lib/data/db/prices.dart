import 'package:drift/drift.dart';

import 'database.dart';

/// Sube o baja un precio: por porcentaje o por monto, redondeado a 10
/// centavos (no hay monedas más chicas).
int adjustPrice(int cents, {double percent = 0, int addCents = 0}) {
  final raw = cents * (1 + percent / 100) + addCents;
  final rounded = (raw / 10).round() * 10;
  return rounded < 10 ? 10 : rounded;
}

/// Cambiar varios precios a la vez y anotar lo que no se encontró.
extension PriceOps on AppDatabase {
  /// Productos que además tienen precio por caja o por mayor: esos no cambian
  /// con el de la unidad.
  Future<Set<String>> idsWithOtherPrices() async {
    final rows = await customSelect(
      'SELECT product_id AS id FROM product_packages WHERE deleted_at IS NULL '
      'UNION SELECT product_id FROM price_tiers WHERE deleted_at IS NULL',
    ).get();
    return {for (final r in rows) r.read<String>('id')};
  }

  /// Guarda los precios nuevos, todos o ninguno. Devuelve cuántos cambiaron.
  Future<int> changePrices(Map<String, int> newPrices) => transaction(() async {
    requireEditor();
    var changed = 0;
    for (final MapEntry(key: id, value: cents) in newPrices.entries) {
      if (cents <= 0) {
        throw DbValidationException('El precio debe ser mayor a 0');
      }
      final before = await productById(id);
      if (before == null || before.deletedAt != null) {
        throw DbValidationException(
          'Uno de los productos ya no existe. No se cambió ningún precio.',
        );
      }
      if (before.priceCents == cents) continue;
      await (update(products)..where((p) => p.id.equals(id))).write(
        ProductsCompanion(
          priceCents: Value(cents),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await writeAudit(
        action: AuditAction.priceChanged,
        entityType: 'product',
        entityId: id,
        entityName: before.fullName,
        before: before.toJson(),
        after: (await productById(id))!.toJson(),
      );
      changed++;
    }
    return changed;
  });

  // ───────────────────────── Lo que no se encontró ─────────────────────────

  Stream<List<MissedLookup>> watchMissed() =>
      (select(missedLookups)
            ..where((m) => m.doneAt.isNull())
            ..orderBy([(m) => OrderingTerm.desc(m.at)]))
          .watch();

  /// Cualquiera puede avisar, también un trabajador. Lo mismo escrito dos
  /// veces se anota una sola vez.
  Future<void> reportMissing({String? query, String? photoPath}) async {
    final text = query?.trim();
    if (text != null) {
      final same =
          await (select(missedLookups)..where(
                (m) =>
                    m.doneAt.isNull() &
                    m.query.lower().equals(text.toLowerCase()),
              ))
              .get();
      if (same.isNotEmpty) return;
    }
    await into(missedLookups).insert(
      MissedLookupsCompanion.insert(
        id: newId(),
        query: Value(text == null || text.isEmpty ? null : text),
        photoPath: Value(photoPath),
        actorName: actor.name,
        at: Value(DateTime.now()),
      ),
    );
  }

  /// Se registró el producto o no hacía falta. Devuelve la foto del aviso,
  /// que ya se puede borrar.
  Future<String?> closeMissed(String id) async {
    requireEditor();
    final m = await (select(
      missedLookups,
    )..where((m) => m.id.equals(id))).getSingleOrNull();
    await (update(missedLookups)..where((m) => m.id.equals(id))).write(
      MissedLookupsCompanion(doneAt: Value(DateTime.now())),
    );
    return m?.photoPath;
  }
}
