import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import '../data/worker_mode.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

/// Registro de movimientos: qué se cambió, quién y cuándo. Permite revertir.
class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});

  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> {
  AuditPeriod _period = AuditPeriod.week;
  AuditKind _kind = AuditKind.all;
  String? _actorId;

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(actorProvider);
    final all = actor.canCustomize;
    final filter = (
      period: _period,
      kind: _kind,
      // El encargado ve y deshace lo suyo.
      actorId: all ? _actorId : actor.id,
    );
    final entries = ref.watch(auditProvider(filter));
    final actors = ref.watch(auditActorsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: Text(all ? 'Registro de movimientos' : 'Mis cambios'),
      ),
      body: Column(
        children: [
          _ChipsRow<AuditPeriod>(
            values: AuditPeriod.values,
            selected: _period,
            label: (p) => switch (p) {
              AuditPeriod.today => 'Hoy',
              AuditPeriod.week => '7 días',
              AuditPeriod.month => '30 días',
              AuditPeriod.all => 'Todo',
            },
            onChanged: (p) => setState(() => _period = p),
          ),
          _ChipsRow<AuditKind>(
            values: AuditKind.values,
            selected: _kind,
            label: (k) => switch (k) {
              AuditKind.all => 'Todos',
              AuditKind.prices => 'Precios',
              AuditKind.stock => 'Stock',
              AuditKind.products => 'Productos',
              AuditKind.sections => 'Secciones',
              AuditKind.suppliers => 'Proveedores',
              AuditKind.deletions => 'Eliminados y anulados',
              AuditKind.reverts => 'Revertidos',
            },
            onChanged: (k) => setState(() => _kind = k),
          ),
          if (all && actors.length > 1)
            _ChipsRow<String?>(
              values: [null, ...actors.map((a) => a.id)],
              selected: _actorId,
              label: (id) => id == null
                  ? 'Todas las personas'
                  : actors.firstWhere((a) => a.id == id).name,
              onChanged: (id) => setState(() => _actorId = id),
            ),
          const Divider(height: 1),
          Expanded(
            child: entries.when(
              loading: () => const DelayedLoading(),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (list) => list.isEmpty
                  ? const EmptyState(
                      icon: Icons.history,
                      message: 'No hay movimientos en este período.',
                    )
                  : _AuditList(entries: list),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipsRow<T> extends StatelessWidget {
  const _ChipsRow({
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final v in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(label(v)),
                selected: v == selected,
                onSelected: (_) => onChanged(v),
              ),
            ),
        ],
      ),
    );
  }
}

class _AuditList extends ConsumerWidget {
  const _AuditList({required this.entries});
  final List<AuditEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sectionNames = ref.watch(allSectionNamesProvider).value ?? const {};
    // Lista plana con encabezados por día.
    final rows = <Object>[];
    String? lastDay;
    for (final e in entries) {
      final day = dayLabel(e.at);
      if (day != lastDay) {
        rows.add(day);
        lastDay = day;
      }
      rows.add(e);
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        if (r is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              r,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          );
        }
        final e = r as AuditEntry;
        return AuditTile(entry: e, sectionNames: sectionNames);
      },
    );
  }
}

/// Una fila del registro. Al tocarla muestra el detalle y permite revertir.
class AuditTile extends ConsumerWidget {
  const AuditTile({super.key, required this.entry, required this.sectionNames});
  final AuditEntry entry;
  final Map<String, String> sectionNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final theme = Theme.of(context);
    final reverted = e.revertedBy != null;
    final summary = auditSummary(e);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        child: Icon(actionIcon(e.action), color: theme.colorScheme.primary),
      ),
      title: Text(
        '${actionLabel(e.action)}: ${e.targetName}',
        style: reverted
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: Text(
        [
          ?summary,
          '${e.actorName} · ${DateFormat.Hm('es').format(e.at)}'
              '${reverted ? ' · revertido' : ''}',
        ].join('\n'),
      ),
      isThreeLine: summary != null,
      onTap: () => showAuditDetail(context, ref, e, sectionNames),
    );
  }
}

Future<void> showAuditDetail(
  BuildContext context,
  WidgetRef ref,
  AuditEntry e,
  Map<String, String> sectionNames,
) {
  final db = ref.read(dbProvider);
  final changes = auditChanges(e, sectionNames);
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              actionLabel(e.action),
              style: Theme.of(c).textTheme.titleLarge,
            ),
            Text(e.targetName, style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${e.actorName} · '
              '${DateFormat("EEEE d 'de' MMMM, HH:mm", 'es').format(e.at)}',
              style: Theme.of(c).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (changes.isNotEmpty)
              Flexible(
                child: SingleChildScrollView(
                  child: Table(
                    columnWidths: const {
                      0: IntrinsicColumnWidth(),
                      1: FlexColumnWidth(),
                      2: FlexColumnWidth(),
                    },
                    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                    children: [
                      TableRow(
                        children: [
                          const SizedBox(),
                          _head(c, 'Antes'),
                          _head(c, 'Después'),
                        ],
                      ),
                      for (final ch in changes)
                        TableRow(
                          children: [
                            _cell(c, ch.label, bold: true),
                            _cell(c, ch.before ?? '—', strike: true),
                            _cell(c, ch.after ?? '—'),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            if (db.canRevert(e))
              FilledButton.tonalIcon(
                icon: const Icon(Icons.undo),
                label: const Text('Revertir este cambio'),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: c,
                    builder: (d) => AlertDialog(
                      title: const Text('¿Revertir este cambio?'),
                      content: Text(revertExplanation(e)),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(d, false),
                          child: const Text('Cancelar'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(d, true),
                          child: const Text('Revertir'),
                        ),
                      ],
                    ),
                  );
                  if (ok != true || !c.mounted) return;
                  try {
                    await db.revert(e);
                    if (c.mounted) {
                      Navigator.pop(c);
                      showSnack(context, 'Cambio revertido');
                    }
                  } on DbValidationException catch (err) {
                    if (c.mounted) showSnack(c, err.message, error: true);
                  }
                },
              )
            else if (e.revertedBy != null)
              const Text(
                'Este cambio ya fue revertido.',
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    ),
  );
}

Widget _head(BuildContext c, String t) => Padding(
  padding: const EdgeInsets.all(6),
  child: Text(t, style: Theme.of(c).textTheme.labelMedium),
);

Widget _cell(
  BuildContext c,
  String t, {
  bool bold = false,
  bool strike = false,
}) => Padding(
  padding: const EdgeInsets.all(6),
  child: Text(
    t,
    style: TextStyle(
      fontWeight: bold ? FontWeight.w600 : null,
      color: strike ? Theme.of(c).colorScheme.outline : null,
    ),
  ),
);

// ───────────────────────── Textos ─────────────────────────

String dayLabel(DateTime at) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(at.year, at.month, at.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'Hoy';
  if (diff == 1) return 'Ayer';
  final s = DateFormat("EEEE d 'de' MMMM", 'es').format(at);
  return s[0].toUpperCase() + s.substring(1);
}

IconData actionIcon(AuditAction a) => switch (a) {
  AuditAction.productCreated || AuditAction.sectionCreated => Icons.add,
  AuditAction.productUpdated ||
  AuditAction.sectionUpdated => Icons.edit_outlined,
  AuditAction.priceChanged => Icons.sell_outlined,
  AuditAction.productDeleted ||
  AuditAction.sectionDeleted => Icons.delete_outline,
  AuditAction.productRestored || AuditAction.sectionRestored => Icons.restore,
  AuditAction.reverted => Icons.undo,
  AuditAction.stockIn => Icons.add_box_outlined,
  AuditAction.stockOut => Icons.indeterminate_check_box_outlined,
  AuditAction.lotUpdated => Icons.event_outlined,
  AuditAction.supplierCreated ||
  AuditAction.supplierUpdated ||
  AuditAction.supplierDeleted => Icons.local_shipping_outlined,
  AuditAction.saleVoided => Icons.block,
};

String actionLabel(AuditAction a) => switch (a) {
  AuditAction.productCreated => 'Producto nuevo',
  AuditAction.productUpdated => 'Producto editado',
  AuditAction.priceChanged => 'Cambio de precio',
  AuditAction.productDeleted => 'Producto eliminado',
  AuditAction.productRestored => 'Producto restaurado',
  AuditAction.sectionCreated => 'Sección nueva',
  AuditAction.sectionUpdated => 'Sección editada',
  AuditAction.sectionDeleted => 'Sección eliminada',
  AuditAction.sectionRestored => 'Sección restaurada',
  AuditAction.reverted => 'Revertido',
  AuditAction.stockIn => 'Entrada',
  AuditAction.stockOut => 'Salida',
  AuditAction.lotUpdated => 'Vencimiento cambiado',
  AuditAction.supplierCreated => 'Proveedor nuevo',
  AuditAction.supplierUpdated => 'Proveedor editado',
  AuditAction.supplierDeleted => 'Proveedor eliminado',
  AuditAction.saleVoided => 'Venta anulada',
};

/// Línea corta debajo del título (por ejemplo "Bs 18,00 → Bs 19,00").
String? auditSummary(AuditEntry e) {
  final b = decodeSnapshot(e.beforeJson), a = decodeSnapshot(e.afterJson);
  if (e.entityType == 'product') {
    final from = b?['priceCents'] as int?, to = a?['priceCents'] as int?;
    if (from != null && to != null && from != to) {
      return '${formatBs(from)} → ${formatBs(to)}';
    }
    if (e.action == AuditAction.productCreated && to != null) {
      return 'Precio ${formatBs(to)}';
    }
  }
  if (e.action == AuditAction.saleVoided) {
    return 'Era de ${formatBs(a!['totalCents'] as int)}';
  }
  if (e.action == AuditAction.stockIn || e.action == AuditAction.stockOut) {
    final cost = a?['totalCostCents'] as int?;
    return [
      '${e.action == AuditAction.stockIn ? '+' : '−'}'
          '${formatQty((a!['qty'] as num).toDouble())}',
      if (a['reason'] != null) '${a['reason']}',
      if (a['supplier'] != null) '${a['supplier']}',
      if (cost != null) 'costó ${formatBs(cost)}',
    ].join(' · ');
  }
  if (e.action == AuditAction.productUpdated ||
      e.action == AuditAction.supplierUpdated ||
      e.action == AuditAction.sectionUpdated ||
      e.action == AuditAction.reverted) {
    final n = auditChanges(e, const {}).length;
    if (n > 0) return n == 1 ? '1 dato cambiado' : '$n datos cambiados';
  }
  return null;
}

String revertExplanation(AuditEntry e) {
  final (what, whatCap) = switch (e.entityType) {
    'product' => ('el producto', 'El producto'),
    'supplier' => ('el proveedor', 'El proveedor'),
    _ => ('la sección', 'La sección'),
  };
  return switch (e.action) {
    AuditAction.productCreated ||
    AuditAction.sectionCreated ||
    AuditAction.productRestored ||
    AuditAction.sectionRestored =>
      'Se enviará $what "${e.targetName}" a la papelera.',
    AuditAction.stockIn =>
      'Se quitará esta entrada del stock de "${e.targetName}".',
    AuditAction.stockOut =>
      'Lo que salió volverá al stock de "${e.targetName}".',
    AuditAction.lotUpdated =>
      'El lote de "${e.targetName}" volverá a su vencimiento anterior.',
    AuditAction.supplierCreated => 'Se quitará $what "${e.targetName}".',
    AuditAction.productDeleted ||
    AuditAction.supplierDeleted ||
    AuditAction.sectionDeleted => 'Se recuperará $what "${e.targetName}".',
    _ =>
      '$whatCap "${e.targetName}" volverá a quedar como estaba antes de este cambio.',
  };
}

class FieldChange {
  FieldChange(this.label, this.before, this.after);
  final String label;
  final String? before;
  final String? after;
}

const _productLabels = {
  'name': 'Nombre',
  'brand': 'Marca',
  'presentation': 'Presentación',
  'priceCents': 'Precio',
  'saleUnit': 'Se vende por',
  'stock': 'Stock',
  'minStock': 'Avisar con',
  'location': 'Ubicación',
  'barcode': 'Código',
  'sectionId': 'Sección',
  'deletedAt': 'Estado',
};

const _supplierLabels = {
  'name': 'Nombre',
  'phone': 'Teléfono',
  'note': 'Nota',
  'deletedAt': 'Estado',
};

const _stockLabels = {'stock': 'Stock', 'expiresAt': 'Vence'};

const _sectionLabels = {
  'name': 'Nombre',
  'icon': 'Ícono',
  'color': 'Color',
  'deletedAt': 'Estado',
};

/// Datos que cambiaron entre antes y después.
List<FieldChange> auditChanges(AuditEntry e, Map<String, String> sectionNames) {
  final b = decodeSnapshot(e.beforeJson) ?? const {};
  final a = decodeSnapshot(e.afterJson) ?? const {};
  final labels = switch (e.entityType) {
    'product' => _productLabels,
    'stock' => _stockLabels,
    'supplier' => _supplierLabels,
    'sale' => const <String, String>{},
    _ => _sectionLabels,
  };
  final out = <FieldChange>[];
  final creating = e.beforeJson == null;
  for (final MapEntry(key: k, value: label) in labels.entries) {
    final bv = b[k], av = a[k];
    if (k == 'deletedAt') {
      if ((bv == null) != (av == null) && !creating) {
        out.add(
          FieldChange(
            label,
            bv == null ? 'Activo' : 'En papelera',
            av == null ? 'Activo' : 'En papelera',
          ),
        );
      }
      continue;
    }
    if (bv == av && !creating) continue;
    // El stock inicial tiene su propio movimiento (Entrada).
    if (creating && (av == null || k == 'stock')) continue;
    String? fmt(Object? v) {
      if (v == null) return null;
      return switch (k) {
        'priceCents' => formatBs(v as int),
        'icon' => sectionIcons[sectionIconKey(v as String)]!.$2,
        'stock' || 'minStock' => formatQty((v as num).toDouble()),
        'saleUnit' => v == SaleUnit.kg.index ? 'Kilo' : 'Unidad',
        'expiresAt' => DateFormat(
          'd MMM yyyy',
          'es',
        ).format(DateTime.fromMillisecondsSinceEpoch(v as int)),
        'sectionId' => sectionNames[v] ?? '(sección)',
        'color' => '●',
        _ => '$v',
      };
    }

    out.add(FieldChange(label, creating ? null : fmt(bv), fmt(av)));
  }
  return out;
}
