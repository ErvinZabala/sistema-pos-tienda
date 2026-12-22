import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'audit_screen.dart' show dayLabel;
import 'widgets/product_widgets.dart';

String _payment(PaymentMethod m) => m == PaymentMethod.cash ? 'Efectivo' : 'QR';

/// Ventas de un día: totales arriba, lista abajo.
class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  late DateTime _day = _today;

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _move(int days) =>
      setState(() => _day = DateTime(_day.year, _day.month, _day.day + days));

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2025),
      lastDate: _today,
    );
    if (d != null) setState(() => _day = d);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(salesDayProvider(_day));
    final canSeeCosts = ref.watch(dbProvider).actor.canSeeCosts;
    return Scaffold(
      appBar: AppBar(title: const Text('Ventas del día')),
      body: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Día anterior',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _move(-1),
              ),
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(dayLabel(_day), textAlign: TextAlign.center),
                  onPressed: _pick,
                ),
              ),
              IconButton(
                tooltip: 'Día siguiente',
                icon: const Icon(Icons.chevron_right),
                onPressed: _day.isBefore(_today) ? () => _move(1) : null,
              ),
            ],
          ),
          Expanded(
            child: data.when(
              loading: () => const DelayedLoading(),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (d) => d.sales.isEmpty
                  ? const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      message: 'No hubo ventas este día.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: d.sales.length + 1,
                      itemBuilder: (_, i) => i == 0
                          ? _Summary(d, canSeeCosts: canSeeCosts)
                          : _SaleTile(d.sales[i - 1]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.day, {required this.canSeeCosts});
  final SalesDay day;
  final bool canSeeCosts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onPrimaryContainer;
    Widget row(String label, int cents) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: fg)),
          ),
          Text(
            formatBs(cents),
            style: TextStyle(color: fg, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            day.count == 1 ? '1 venta' : '${day.count} ventas',
            style: TextStyle(color: fg),
          ),
          Text(
            formatBs(day.totalCents),
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: fg,
            ),
          ),
          row('Efectivo', day.totalBy(PaymentMethod.cash)),
          row('QR', day.totalBy(PaymentMethod.qr)),
          if (canSeeCosts) ...[
            row('Ganancia', day.profitCents),
            if (day.withoutCostCents > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'La ganancia no incluye ${formatBs(day.withoutCostCents)} '
                  'vendidos sin costo anotado.',
                  style: theme.textTheme.bodySmall?.copyWith(color: fg),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile(this.s);
  final SaleWithItems s;

  @override
  Widget build(BuildContext context) {
    final names = s.items.map((i) => i.productName).join(', ');
    final strike = s.voided
        ? const TextStyle(decoration: TextDecoration.lineThrough)
        : null;
    return ListTile(
      title: Text(
        names,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: strike,
      ),
      subtitle: Text(
        '${DateFormat.Hm('es').format(s.sale.soldAt)} · '
        '${_payment(s.sale.payment)} · ${s.sale.sellerName}'
        '${s.voided ? ' · Anulada' : ''}',
      ),
      trailing: Text(
        formatBs(s.sale.totalCents),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold)
            .merge(strike),
      ),
      onTap: () => context.push('/sales/${s.sale.id}'),
    );
  }
}

/// Detalle de una venta, con la opción de anularla.
class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final String saleId;

  Future<void> _void(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Anular esta venta?'),
        content: const Text(
          'Los productos vuelven al stock y la venta deja de sumar en el día. '
          'No se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Anular'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(dbProvider).voidSale(saleId);
      if (context.mounted) showSnack(context, 'Venta anulada');
    } on DbValidationException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(saleProvider(saleId)).value;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Venta')),
        body: const DelayedLoading(),
      );
    }
    final theme = Theme.of(context);
    final sale = s.sale;
    final received = sale.receivedCents;
    return Scaffold(
      appBar: AppBar(title: const Text('Venta')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(
            '${dayLabel(sale.soldAt)}, ${DateFormat.Hm('es').format(sale.soldAt)} · ${sale.sellerName}',
          ),
          if (s.voided)
            Text(
              'Anulada por ${sale.voidedByName}',
              style: TextStyle(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
          const Divider(height: 24),
          for (final i in s.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                i.packageName == null
                    ? i.productName
                    : '${i.productName} · ${i.packageName}',
              ),
              subtitle: Text(
                '${formatQty(i.qty)}${i.isKg ? ' kg' : ''} × ${formatBs(i.unitPriceCents)}',
              ),
              trailing: Text(
                formatBs(i.totalCents),
                style: theme.textTheme.titleMedium,
              ),
            ),
          const Divider(height: 24),
          Text(
            'Total ${formatBs(sale.totalCents)}',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            received == null
                ? 'Pago: ${_payment(sale.payment)}'
                : 'Pagó con ${formatBs(received)}, cambio ${formatBs(received - sale.totalCents)}',
          ),
          if (!s.voided) ...[
            const SizedBox(height: 32),
            OutlinedButton.icon(
              icon: const Icon(Icons.block),
              label: const Text('Anular venta'),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                minimumSize: const Size(64, 52),
              ),
              onPressed: () => _void(context, ref),
            ),
          ],
        ],
      ),
    );
  }
}
