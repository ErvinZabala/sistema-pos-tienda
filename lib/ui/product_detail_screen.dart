import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../core/features.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/providers.dart';
import '../data/worker_mode.dart';
import 'widgets/cart_actions.dart';
import 'widgets/date_field.dart';
import 'widgets/product_widgets.dart';

/// Ficha del producto: lo más importante es el PRECIO, bien grande.
class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({
    super.key,
    required this.productId,
    this.packageId,
  });
  final String productId;

  /// Si se escaneó la caja o el paquete: su precio se muestra primero.
  final String? packageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(productDetailProvider(productId));
    return detail.when(
      loading: () => Scaffold(appBar: AppBar(), body: const DelayedLoading()),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
      data: (d) {
        if (d == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              message: 'Producto no encontrado',
            ),
          );
        }
        return _Detail(d, packageId: packageId);
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail(this.d, {this.packageId});
  final ProductDetail d;
  final String? packageId;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar producto?'),
        content: Text('"${d.product.fullName}" irá a la papelera.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(dbProvider).deleteProduct(d.product.id);
    if (context.mounted) {
      showSnack(context, 'Producto eliminado');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(canEditProvider);
    final p = d.product;
    final theme = Theme.of(context);
    final isKg = p.saleUnit == SaleUnit.kg;
    final unitLabel = isKg ? 'kg' : 'unid.';
    final scanned = d.packages.where((x) => x.id == packageId).firstOrNull;
    final lowStock = p.minStock != null && p.stock <= p.minStock!;

    return Scaffold(
      appBar: AppBar(
        title: Text(d.section.name),
        actions: [
          if (ref.watch(canUnlockProvider))
            IconButton(
              tooltip: 'Cambiar con PIN',
              icon: const Icon(Icons.lock_outline),
              onPressed: () => context.push('/unlock'),
            ),
          if (canEdit) ...[
            IconButton(
              tooltip: 'Editar',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push('/product/${p.id}/edit'),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'delete') _delete(context, ref);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (d.photos.isNotEmpty)
            Container(
              height: 250,
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              clipBehavior: Clip.antiAlias,
              child: PageView(
                children: [
                  for (final ph in d.photos)
                    GestureDetector(
                      onTap: () => _openPhoto(context, ph.localPath),
                      child: Image.file(
                        PhotoStorage.instance.resolve(ph.localPath),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image, size: 64),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: theme.textTheme.headlineSmall),
                if (p.brand != null || p.presentation != null)
                  Text(
                    [p.brand, p.presentation].whereType<String>().join(' · '),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 12),
                // ── PRECIO GRANDE ──
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: kPriceYellow,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      if (scanned != null)
                        Text(
                          '${scanned.name} (${formatQty(scanned.units)} $unitLabel)',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: kOnPriceYellow,
                          ),
                        ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatBs(scanned?.priceCents ?? p.priceCents),
                          style: theme.textTheme.displayMedium?.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1.5,
                            color: kOnPriceYellow,
                          ),
                        ),
                      ),
                      Text(
                        scanned != null
                            ? 'Suelto: ${formatBs(p.priceCents)}'
                            : isKg
                            ? 'por kilo'
                            : 'por unidad',
                        style: TextStyle(color: kOnPriceYellow),
                      ),
                    ],
                  ),
                ),
                _OtherSizes(product: p),
                if (d.packages.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Por caja o paquete',
                    style: theme.textTheme.titleMedium,
                  ),
                  for (final pk in d.packages)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(pk.name),
                      subtitle: Text('${formatQty(pk.units)} $unitLabel'),
                      trailing: Text(
                        formatBs(pk.priceCents),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
                if (d.tiers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Precio por mayor', style: theme.textTheme.titleMedium),
                  for (final t in d.tiers)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.trending_down),
                      title: Text('Desde ${formatQty(t.minQty)} $unitLabel'),
                      trailing: Text(
                        '${formatBs(t.unitPriceCents)} c/u',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Agregar a la venta'),
                    onPressed: () async {
                      if (scanned != null) {
                        await ref
                            .read(cartProvider.notifier)
                            .add(p.id, packageId: scanned.id);
                      } else if (!await addToCart(context, ref, p.id)) {
                        return;
                      }
                      if (context.mounted) context.push('/sale');
                    },
                  ),
                ),
                const Divider(height: 32),
                _InfoRow(
                  icon: Icons.warehouse_outlined,
                  label: 'Stock',
                  value: p.tracksStock
                      ? '${formatQty(p.stock)} $unitLabel'
                      : 'No se cuenta',
                  highlight: p.tracksStock && (p.stock <= 0 || lowStock),
                  note: !p.tracksStock
                      ? null
                      : p.stock <= 0
                      ? 'Agotado'
                      : lowStock
                      ? 'Stock bajo'
                      : null,
                ),
                if (canEdit) _StockActions(product: p, packageId: scanned?.id),
                _Lots(product: p, unitLabel: unitLabel),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  children: [
                    if (ref.watch(dbProvider).actor.canSeeCosts)
                      _CostRow(product: p),
                    if (p.minStock != null)
                      _InfoRow(
                        icon: Icons.notifications_outlined,
                        label: 'Avisar con',
                        value: '${formatQty(p.minStock!)} $unitLabel',
                      ),
                    if (p.location != null)
                      _InfoRow(
                        icon: Icons.place_outlined,
                        label: 'Ubicación',
                        value: p.location!,
                      ),
                    if (kUseBarcodes && p.barcode != null)
                      _InfoRow(
                        icon: Icons.qr_code,
                        label: 'Código',
                        value: p.barcode!,
                      ),
                    _InfoRow(
                      icon: Icons.category_outlined,
                      label: 'Sección',
                      value: d.section.name,
                    ),
                  ],
                ),
                if (canEdit) _PriceHistory(productId: p.id),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openPhoto(BuildContext context, String path) {
    showDialog(
      context: context,
      builder: (c) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                child: Image.file(PhotoStorage.instance.resolve(path)),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: IconButton.filledTonal(
                onPressed: () => Navigator.pop(c),
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Los tamaños del mismo producto con sus precios, y el botón para agregar
/// otro sin volver a escribir el nombre.
class _OtherSizes extends ConsumerWidget {
  const _OtherSizes({required this.product});
  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final family =
        ref
            .watch(familyProvider((name: product.name, brand: product.brand)))
            .value ??
        const <Product>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (family.length > 1) ...[
          const SizedBox(height: 16),
          Text(
            'Todos los tamaños',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SoftCard(
            children: [
              for (final p in family)
                SizePriceRow(
                  product: p,
                  selected: p.id == product.id,
                  onTap: p.id == product.id
                      ? null
                      : () => context.pushReplacement('/product/${p.id}'),
                ),
            ],
          ),
        ],
        if (ref.watch(canEditProvider)) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52)),
            icon: const Icon(Icons.add),
            label: const Text('Agregar otro tamaño'),
            onPressed: () => context.push('/product/new?like=${product.id}'),
          ),
        ],
      ],
    );
  }
}

class _StockActions extends StatelessWidget {
  const _StockActions({required this.product, this.packageId});
  final Product product;
  final String? packageId;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            icon: const Icon(Icons.add_box_outlined),
            label: const Text('Entrada'),
            onPressed: () => context.push(
              '/product/${product.id}/stock-in'
              '${packageId == null ? '' : '?package=$packageId'}',
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52)),
            icon: const Icon(Icons.tune),
            label: const Text('Ajustar'),
            onPressed: () =>
                context.push('/product/${product.id}/stock-adjust'),
          ),
        ),
      ],
    ),
  );
}

/// Lotes con existencias, en el orden en que conviene venderlos.
class _Lots extends ConsumerWidget {
  const _Lots({required this.product, required this.unitLabel});
  final Product product;
  final String unitLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lots = ref.watch(lotsProvider(product.id)).value ?? const [];
    if (lots.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(
          lots.length == 1 ? 'Lote' : 'Lotes (venda primero el de arriba)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final l in lots)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${formatQty(l.lot.remainingQty)} $unitLabel · '
              '${l.lot.expiresAt == null ? 'Sin fecha de vencimiento' : expiryText(l.lot.expiresAt!)}',
              style: TextStyle(color: expiryColor(l.lot.expiresAt)),
            ),
            subtitle: Text(
              [
                if (l.lot.expiresAt != null)
                  'Vence: ${formatDay(l.lot.expiresAt!)}',
                'Entró: ${formatDay(l.lot.receivedAt)}',
                if (l.supplierName != null) l.supplierName!,
              ].join(' · '),
            ),
            trailing: !ref.watch(canEditProvider)
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'Opciones del lote',
                    onSelected: (v) async {
                      final db = ref.read(dbProvider);
                      switch (v) {
                        case 'date':
                          final d = await pickExpiry(context, l.lot.expiresAt);
                          if (d != null) await db.setLotExpiry(l.lot.id, d);
                        case 'nodate':
                          await db.setLotExpiry(l.lot.id, null);
                        case 'remove':
                          context.push(
                            '/product/${product.id}/stock-adjust?lot=${l.lot.id}',
                          );
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'date',
                        child: Text('Cambiar vencimiento'),
                      ),
                      if (l.lot.expiresAt != null)
                        const PopupMenuItem(
                          value: 'nodate',
                          child: Text('Quitar vencimiento'),
                        ),
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Dar de baja'),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}

/// Costo de la última compra y cuánto se gana con el precio actual.
class _CostRow extends ConsumerWidget {
  const _CostRow({required this.product});
  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lot = ref.watch(lastCostProvider(product.id)).value;
    if (lot == null) return const SizedBox.shrink();
    final cost = (lot.totalCostCents! / lot.initialQty).round();
    final profit = product.priceCents - cost;
    return Column(
      children: [
        _InfoRow(
          icon: Icons.shopping_bag_outlined,
          label: 'Último costo',
          value: formatBs(cost),
        ),
        _InfoRow(
          icon: Icons.savings_outlined,
          label: 'Ganancia',
          value: formatBs(profit),
          highlight: profit <= 0,
          note: profit <= 0 ? 'Revise el precio' : null,
        ),
      ],
    );
  }
}

/// Últimos cambios de precio del producto (solo si cambió alguna vez).
class _PriceHistory extends ConsumerWidget {
  const _PriceHistory({required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(priceHistoryProvider(productId)).value ?? const [];
    if (list.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final fmt = DateFormat("d MMM yyyy", 'es');
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Historial de precios', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final c in list.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      fmt.format(c.at),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      c.fromCents == null
                          ? '${formatBs(c.toCents)} (inicial)'
                          : '${formatBs(c.fromCents!)} → ${formatBs(c.toCents)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(c.actorName, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
    this.note,
  });
  final IconData icon;
  final String label;
  final String value;
  final bool highlight;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            icon,
            size: 22,
            color: highlight
                ? error
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Text('$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
          Expanded(
            child: Text(
              note == null ? value : '$value  ($note)',
              style: highlight ? TextStyle(color: error) : null,
            ),
          ),
        ],
      ),
    );
  }
}
