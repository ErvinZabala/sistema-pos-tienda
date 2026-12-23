import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/date_field.dart';
import 'widgets/product_widgets.dart';

/// Alertas: lo vencido, lo que está por vencer, lo agotado y el stock bajo.
class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(alertsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Alertas')),
      body: alerts.when(
        loading: () => const DelayedLoading(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (a) {
          if (a.total == 0) {
            return const EmptyState(
              icon: Icons.check_circle_outline,
              message: 'Todo en orden.\nNada por vencer ni por acabarse.',
            );
          }
          List<ExpiryAlert> between(int min, int max) => [
            for (final e in a.expiring)
              if (e.daysLeft >= min && e.daysLeft <= max) e,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              ..._expiry('Vencidos: retirar', between(-100000, -1)),
              ..._expiry('Vencen en 7 días o menos', between(0, 7)),
              ..._expiry('Vencen en 15 días o menos', between(8, 15)),
              ..._expiry('Vencen en 30 días o menos', between(16, 30)),
              ..._stock('Agotados', a.out),
              ..._stock('Queda poco', a.low),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _expiry(String title, List<ExpiryAlert> list) => [
    if (list.isNotEmpty) _Header('$title (${list.length})'),
    for (final e in list) _ExpiryTile(e),
  ];

  List<Widget> _stock(String title, List<Product> list) => [
    if (list.isNotEmpty) _Header('$title (${list.length})'),
    for (final p in list) _StockTile(p),
  ];
}

String _qty(Product p, double q) =>
    '${formatQty(q)} ${p.saleUnit == SaleUnit.kg ? 'kg' : 'unid.'}';

class _ExpiryTile extends StatelessWidget {
  const _ExpiryTile(this.alert);
  final ExpiryAlert alert;

  @override
  Widget build(BuildContext context) {
    final date = alert.lot.expiresAt!;
    return ListTile(
      leading: Icon(Icons.event_busy, color: expiryColor(date)),
      title: Text(alert.product.fullName),
      subtitle: Text(
        '${expiryText(date)} · ${_qty(alert.product, alert.lot.remainingQty)}',
        style: TextStyle(color: expiryColor(date)),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/product/${alert.product.id}'),
    );
  }
}

class _StockTile extends StatelessWidget {
  const _StockTile(this.product);
  final Product product;

  @override
  Widget build(BuildContext context) {
    final p = product;
    return ListTile(
      leading: Icon(
        p.stock <= 0
            ? Icons.remove_shopping_cart_outlined
            : Icons.trending_down,
      ),
      title: Text(p.fullName),
      subtitle: Text(
        p.stock <= 0
            ? 'No queda nada'
            : 'Quedan ${_qty(p, p.stock)} (avisar con ${_qty(p, p.minStock!)})',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/product/${p.id}'),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
