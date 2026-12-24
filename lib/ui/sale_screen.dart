import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/features.dart';
import '../core/money.dart';
import '../data/providers.dart';
import '../data/worker_mode.dart';
import 'widgets/cart_actions.dart';
import 'widgets/product_widgets.dart';

/// Venta en curso: lo que lleva el cliente y el total.
class SaleScreen extends ConsumerWidget {
  const SaleScreen({super.key});

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Vaciar la venta?'),
        content: const Text('Se quitarán todos los productos.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Vaciar'),
          ),
        ],
      ),
    );
    if (ok == true) ref.read(cartProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final theme = Theme.of(context);
    // Lo que se lleva de cada producto, sumando sueltos y cajas.
    final needed = <String, double>{};
    for (final l in cart) {
      needed[l.product.id] = (needed[l.product.id] ?? 0) + l.baseQty;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Venta'),
        actions: [
          if (cart.isNotEmpty)
            IconButton(
              tooltip: 'Vaciar',
              icon: const Icon(Icons.remove_shopping_cart_outlined),
              onPressed: () => _clear(context, ref),
            ),
          if (ref.watch(canEditProvider))
            IconButton(
              tooltip: 'Ventas del día',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => context.push('/sales'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(
                      kUseBarcodes ? Icons.qr_code_scanner : Icons.photo_camera,
                    ),
                    label: const Text(kUseBarcodes ? 'Escanear' : 'Foto'),
                    onPressed: () => context.push(
                      kUseBarcodes ? '/scan?mode=sale' : '/identify?mode=sale',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.search),
                    label: const Text('Buscar'),
                    onPressed: () => context.push('/search?mode=sale'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: cart.isEmpty
                ? const EmptyState(
                    icon: Icons.shopping_cart_outlined,
                    message: 'Agregue lo que lleva el cliente\ncon una foto o buscando el nombre',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: cart.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) => _LineTile(
                      cart[i],
                      short:
                          cart[i].product.tracksStock &&
                          needed[cart[i].product.id]! > cart[i].product.stock,
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: cart.isEmpty
          ? null
          : Material(
              color: Colors.white,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text('Total', style: theme.textTheme.titleLarge),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                formatBs(cartTotal(cart)),
                                style: theme.textTheme.displaySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.payments_outlined),
                          label: const Text('Cobrar'),
                          onPressed: () => context.push('/sale/charge'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _LineTile extends ConsumerWidget {
  const _LineTile(this.line, {required this.short});
  final SaleLine line;

  /// El stock anotado no alcanza.
  final bool short;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(cartProvider.notifier);
    final theme = Theme.of(context);
    final l = line;
    final wholesale =
        l.package == null && l.unitPriceCents != l.product.priceCents;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  lineName(l),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatBs(l.totalCents),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatBs(l.unitPriceCents)} ${l.isKg ? 'el kilo' : 'c/u'}'
                  '${wholesale ? ' (por mayor)' : ''}',
                ),
              ),
              if (!l.isKg)
                IconButton(
                  tooltip: l.qty <= 1 ? 'Quitar' : 'Menos',
                  icon: Icon(
                    l.qty <= 1
                        ? Icons.delete_outline
                        : Icons.remove_circle_outline,
                  ),
                  onPressed: () => cart.setQty(l, l.qty - 1),
                )
              else
                IconButton(
                  tooltip: 'Quitar',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => cart.setQty(l, 0),
                ),
              OutlinedButton(
                onPressed: () async {
                  final q = await askQty(context, l);
                  if (q != null) cart.setQty(l, q);
                },
                child: Text(
                  '${formatQty(l.qty)}${l.isKg ? ' kg' : ''}',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              if (!l.isKg)
                IconButton(
                  tooltip: 'Más',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => cart.setQty(l, l.qty + 1),
                ),
            ],
          ),
          if (short)
            Text(
              'En stock figura ${formatQty(l.product.stock)}. Puede vender igual; después corrija el stock.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
        ],
      ),
    );
  }
}
