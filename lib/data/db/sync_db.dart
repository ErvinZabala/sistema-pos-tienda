import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../transfer_file.dart' show isPhotoName;
import 'database.dart';
import 'inventory.dart';

typedef Doc = Map<String, Object?>;

/// Algo de este celular que la nube todavía no tiene.
class LocalChange {
  LocalChange({
    required this.kind,
    required this.id,
    required this.data,
    required this.hash,
    required this.at,
    required this.base,
    this.delta = 0,
    this.remaining = 0,
  });
  final String kind;
  final String id;
  final Doc data;
  final String hash;

  /// Milisegundos.
  final int at;
  final int base;

  /// Lotes: cuánto cambió desde la última vez, y cuánto quedaba al enviarlo.
  final double delta;
  final double remaining;

  Doc toRequest() => {
    'kind': kind,
    'id': id,
    'data': data,
    'at': at,
    'base': base,
    if (kind == 'lot') 'delta': delta,
  };

  Doc toJson() => {...toRequest(), 'hash': hash, 'remaining': remaining};

  factory LocalChange.fromJson(Map<String, dynamic> j) => LocalChange(
    kind: j['kind'] as String,
    id: j['id'] as String,
    data: j['data'] as Doc,
    hash: j['hash'] as String,
    at: j['at'] as int,
    base: j['base'] as int,
    delta: (j['delta'] as num? ?? 0).toDouble(),
    remaining: (j['remaining'] as num).toDouble(),
  );
}

double _r(num v) => (v * 1000).roundToDouble() / 1000;

String _hash(Object o) => sha1.convert(utf8.encode(jsonEncode(o))).toString();

/// Lo que cada celular comparte con su tienda. Se compara contra la última
/// versión igualada (`sync_rows`), así ningún otro código tiene que avisar.
extension SyncDb on AppDatabase {
  /// En este orden se guardan: primero lo que otros necesitan.
  static const kinds = [
    'section',
    'supplier',
    'product',
    'lot',
    'sale',
    'audit',
    'missed',
  ];

  Map<String, TableInfo> get _tables => {
    'section': sections,
    'supplier': suppliers,
    'product': products,
    'lot': stockLots,
    'sale': sales,
    'audit': auditEntries,
    'missed': missedLookups,
  };

  /// Lo que no viaja: se calcula en cada celular.
  static const _own = {
    'product': {'stock', 'tracks_stock'},
    'lot': {'remaining_qty'},
  };

  Future<List<Doc>> _rows(String sql, [List<Object?> args = const []]) async =>
      [
        for (final r in await customSelect(
          sql,
          variables: [for (final a in args) Variable(a)],
        ).get())
          {...r.data},
      ];

  /// Contenido para enviar, su huella y su fecha en segundos.
  Future<({Doc data, String hash, int at})> _doc(String kind, Doc row) async {
    final id = row['id'];
    final at = (row['updated_at'] ?? row['at']) as int;
    final clean = {...row}
      ..removeWhere(
        (k, _) => k == 'updated_at' || (_own[kind]?.contains(k) ?? false),
      );
    switch (kind) {
      case 'product':
        Future<List<Doc>> children(String t, String cols) => _rows(
          'SELECT id, $cols FROM $t '
          'WHERE product_id = ? AND deleted_at IS NULL ORDER BY id',
          [id],
        );
        final data = {
          'product': clean,
          'photos': await children('product_photos', 'local_path, sort_order'),
          'packages': await children(
            'product_packages',
            'name, units, price_cents, barcode',
          ),
          'tiers': await children('price_tiers', 'min_qty, unit_price_cents'),
        };
        return (data: data, hash: _hash(data), at: at);
      case 'sale':
        return (
          data: {
            'sale': clean,
            'items': await _rows(
              'SELECT * FROM sale_items WHERE sale_id = ? ORDER BY rowid',
              [id],
            ),
          },
          hash: 'v${row['voided_at'] ?? ''}',
          at: at,
        );
      // Solo crecen: basta una marca para saber si cambiaron.
      case 'audit':
        return (data: clean, hash: 'r${row['reverted_by'] ?? ''}', at: at);
      case 'missed':
        return (data: clean, hash: 'd${row['done_at'] ?? ''}', at: at);
      default:
        return (data: clean, hash: _hash(clean), at: at);
    }
  }

  static const _marks = {
    'sale': "'v' || COALESCE(t.voided_at, '')",
    'audit': "'r' || COALESCE(t.reverted_by, '')",
    'missed': "'d' || COALESCE(t.done_at, '')",
  };

  /// Lo que falta enviar, según lo que esa cuenta puede cambiar.
  Future<List<LocalChange>> localChanges(String role, {int limit = 200}) async {
    final out = <LocalChange>[];
    for (final kind in role == 'helper' ? ['lot', 'sale', 'missed'] : kinds) {
      final mark = _marks[kind];
      final rows = await _rows(
        'SELECT t.*, r.hash AS _hash, r.seq AS _seq, r.base_qty AS _base '
        'FROM ${_tables[kind]!.actualTableName} t '
        "LEFT JOIN sync_rows r ON r.kind = '$kind' AND r.id = t.id "
        // Las ventas y el registro son muchos: solo los nuevos o marcados.
        '${mark == null ? '' : 'WHERE r.id IS NULL OR r.hash <> $mark '}'
        'ORDER BY t.rowid',
      );
      for (final row in rows) {
        final known = row.remove('_hash') as String?;
        final seq = row.remove('_seq') as int? ?? 0;
        final base = row.remove('_base') as num? ?? 0;
        final d = await _doc(kind, row);
        final remaining = kind == 'lot'
            ? _r(row['remaining_qty']! as num)
            : 0.0;
        final delta = kind == 'lot' ? _r(remaining - base) : 0.0;
        final changed = role == 'helper' && kind == 'lot'
            ? false // no edita lotes, solo descuenta
            : d.hash != known;
        if (!changed && delta == 0) continue;
        out.add(
          LocalChange(
            kind: kind,
            id: row['id']! as String,
            data: d.data,
            hash: d.hash,
            at: d.at * 1000,
            base: seq,
            delta: delta,
            remaining: remaining,
          ),
        );
        if (out.length >= limit) return out;
      }
    }
    return out;
  }

  Future<SyncRow?> _syncRow(String kind, String id) => (select(
    syncRows,
  )..where((r) => r.kind.equals(kind) & r.id.equals(id))).getSingleOrNull();

  Future<void> _mark(
    String kind,
    String id, {
    required String hash,
    required int seq,
    double base = 0,
  }) => into(syncRows).insertOnConflictUpdate(
    SyncRowsCompanion.insert(
      kind: kind,
      id: id,
      hash: hash,
      seq: Value(seq),
      baseQty: Value(base),
    ),
  );

  Future<double?> _remainingOf(String id) async =>
      ((await _rows('SELECT remaining_qty AS q FROM stock_lots WHERE id = ?', [
                id,
              ])).firstOrNull?['q']
              as num?)
          ?.toDouble();

  /// La nube recibió [sent] y respondió [results], en el mismo orden.
  Future<void> applyPushResult(
    List<LocalChange> sent,
    List<Map<String, dynamic>> results,
  ) => transaction(() async {
    final touched = <String>{};
    for (final (i, c) in sent.indexed) {
      final r = results[i];
      final before = await _syncRow(c.kind, c.id);
      var base = 0.0;
      if (c.kind == 'lot' && r['qty'] != null) {
        base = _r(r['qty'] as num);
        // Lo que se vendió aquí mientras se enviaba.
        final since = _r((await _remainingOf(c.id) ?? 0) - c.remaining);
        await _setQty(c.id, base + since);
        touched.add(c.data['product_id']! as String);
      }
      await _mark(
        c.kind,
        c.id,
        hash: c.hash,
        // Sin aceptar: la nube tiene algo más nuevo, que llegará al recibir.
        seq: r['ok'] as bool ? r['seq'] as int : before?.seq ?? 0,
        base: base,
      );
    }
    for (final id in touched) {
      await refreshStock(id);
    }
  });

  Future<void> _setQty(String lotId, double qty) => customStatement(
    'UPDATE stock_lots SET remaining_qty = ? WHERE id = ?',
    [qty < 0 ? 0.0 : _r(qty), lotId],
  );

  /// Guarda lo que llegó de la nube, todo o nada.
  Future<void> applyPull(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    final sorted = [
      for (final k in kinds)
        for (final r in rows)
          if (r['kind'] == k) r,
    ];
    await transaction(() async {
      await customStatement('PRAGMA defer_foreign_keys = ON');
      final touched = <String>{};
      for (final r in sorted) {
        final kind = r['kind'] as String, id = r['id'] as String;
        final seq = r['seq'] as int, at = (r['at'] as num) ~/ 1000;
        final data = (r['data'] as Map).cast<String, Object?>();
        final known = await _syncRow(kind, id);
        if (known != null && known.seq == seq) continue; // lo envié yo
        final table = _tables[kind]!.actualTableName;
        Future<Doc?> here() async => (await _rows(
          'SELECT * FROM $table WHERE id = ?',
          [id],
        )).firstOrNull;
        final local = await here();
        final mine = local == null ? null : await _doc(kind, local);
        // Cambié lo mismo después y aún no lo envié: gana lo mío.
        final keep = mine != null && mine.hash != known?.hash && mine.at > at;
        if (!keep) await _write(kind, id, data, at);

        var base = 0.0;
        if (kind == 'lot') {
          base = _r(r['qty'] as num);
          final pending = local == null
              ? 0.0
              : _r((local['remaining_qty']! as num) - (known?.baseQty ?? 0));
          await _setQty(id, base + pending);
          touched.add(data['product_id']! as String);
        }
        if (kind == 'product') touched.add(id);
        await _mark(
          kind,
          id,
          hash: keep
              ? known?.hash ?? ''
              : (await _doc(kind, (await here())!)).hash,
          seq: seq,
          base: base,
        );
      }
      for (final id in touched) {
        await refreshStock(id);
      }
      await _fillCosts([
        for (final r in sorted)
          if (r['kind'] == 'sale') r['id'] as String,
      ]);
    });
    notifyAll();
  }

  Future<void> _write(String kind, String id, Doc data, int at) async {
    switch (kind) {
      case 'product':
        await _upsert(products, {...data['product']! as Map, 'id': id}, at);
        for (final (table, key) in [
          (productPhotos as TableInfo, 'photos'),
          (productPackages as TableInfo, 'packages'),
          (priceTiers as TableInfo, 'tiers'),
        ]) {
          await customStatement(
            'DELETE FROM "${table.actualTableName}" WHERE product_id = ?',
            [id],
          );
          for (final x in (data[key] as List? ?? const []).cast<Map>()) {
            if (key == 'photos' && !isPhotoName('${x['local_path']}')) continue;
            await _upsert(table, {...x, 'product_id': id}, at);
          }
        }
      case 'sale':
        await _upsert(sales, {...data['sale']! as Map, 'id': id}, at);
        for (final x in (data['items'] as List? ?? const []).cast<Map>()) {
          await _upsert(saleItems, {...x, 'sale_id': id}, at);
        }
      case 'missed':
        final photo = data['photo_path'];
        await _upsert(missedLookups, {
          ...data,
          'id': id,
          'photo_path': photo is String && isPhotoName(photo) ? photo : null,
        }, at);
      default:
        await _upsert(_tables[kind]!, {
          ...data,
          'id': id,
          if (kind == 'lot') 'remaining_qty': 0,
        }, at);
    }
  }

  /// Solo columnas que existen aquí: lo que mande una versión más nueva y no
  /// se conozca se ignora.
  Future<void> _upsert(TableInfo table, Map data, int at) async {
    final row = {
      for (final c in table.$columns)
        if (data.containsKey(c.name)) c.name: data[c.name],
      if (table.$columns.any((c) => c.name == 'updated_at')) 'updated_at': at,
    };
    // La cantidad del lote se pone aparte: aquí solo al crearlo.
    final updates = row.keys.where((k) => k != 'id' && k != 'remaining_qty');
    await customStatement(
      'INSERT INTO "${table.actualTableName}" '
      '(${row.keys.map((k) => '"$k"').join(', ')}) '
      'VALUES (${List.filled(row.length, '?').join(', ')}) '
      'ON CONFLICT(id) DO UPDATE SET '
      '${updates.map((k) => '"$k" = excluded."$k"').join(', ')}',
      [for (final v in row.values) v is bool ? (v ? 1 : 0) : v],
    );
  }

  /// Un ayudante vende sin ver costos: se completan aquí con los lotes.
  Future<void> _fillCosts(List<String> saleIds) async {
    for (final saleId in saleIds) {
      final items = await (select(
        saleItems,
      )..where((i) => i.saleId.equals(saleId) & i.costCents.isNull())).get();
      for (final i in items) {
        var units = 1.0;
        if (i.packageName != null) {
          final pack =
              await (select(productPackages)
                    ..where(
                      (p) =>
                          p.productId.equals(i.productId) &
                          p.name.equals(i.packageName!) &
                          p.deletedAt.isNull(),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          if (pack == null) continue;
          units = pack.units;
        }
        var taken = 0.0, cost = 0.0;
        var complete = true;
        for (final part in (jsonDecode(i.lotsJson) as List).cast<Map>()) {
          final lot = await lotById('${part['lotId']}');
          final n = (part['qty'] as num).toDouble();
          taken += n;
          if (lot?.totalCostCents == null) {
            complete = false;
          } else {
            cost += lot!.totalCostCents! * n / lot.initialQty;
          }
        }
        if (!complete || _r(taken) != _r(i.qty * units)) continue;
        await (update(saleItems)..where((x) => x.id.equals(i.id))).write(
          SaleItemsCompanion(costCents: Value(cost.round())),
        );
      }
    }
  }

  /// Fotos en uso que faltan subir (o bajar, si no están en el celular).
  Future<Set<String>> photosInUse() async => {
    for (final r in await _rows(
      'SELECT ph.local_path AS f FROM product_photos ph '
      'JOIN products p ON p.id = ph.product_id '
      'WHERE ph.deleted_at IS NULL AND p.deleted_at IS NULL '
      'UNION SELECT photo_path FROM missed_lookups '
      'WHERE done_at IS NULL AND photo_path IS NOT NULL',
    ))
      r['f']! as String,
  };

  Future<Set<String>> sharedPhotos() async => {
    for (final r in await (select(
      syncRows,
    )..where((r) => r.kind.equals('photo'))).get())
      r.id,
  };

  Future<void> markPhoto(String name) => _mark('photo', name, hash: '', seq: 0);

  /// Olvida los números de la nube para volver a recibir todo (por ejemplo,
  /// si la cuenta ahora puede ver más cosas).
  Future<void> forgetSeqs() =>
      update(syncRows).write(const SyncRowsCompanion(seq: Value(0)));

  /// Si este celular tiene algo propio que se perdería al unirse a una tienda.
  Future<bool> hasOwnShop() async =>
      (await _rows(
        'SELECT EXISTS(SELECT 1 FROM products) OR EXISTS(SELECT 1 FROM sales) '
        'OR EXISTS(SELECT 1 FROM suppliers) AS x',
      )).single['x'] ==
      1;
}
