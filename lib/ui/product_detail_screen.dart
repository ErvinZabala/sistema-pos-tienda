import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

/// Ficha del producto: lo más importante es el PRECIO, bien grande.
class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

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
        return _Detail(d);
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail(this.d);
  final ProductDetail d;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar producto?'),
        content: Text('"${d.product.name}" irá a la papelera.'),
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
    final p = d.product;
    final theme = Theme.of(context);
    final isKg = p.saleUnit == SaleUnit.kg;
    final unitLabel = isKg ? 'kg' : 'unid.';
    final lowStock = p.minStock != null && p.stock <= p.minStock!;

    return Scaffold(
      appBar: AppBar(
        title: Text(d.section.name),
        actions: [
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
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (d.photos.isNotEmpty)
            SizedBox(
              height: 260,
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
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(
                        formatBs(p.priceCents),
                        style: theme.textTheme.displayMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        isKg ? 'por kilo' : 'por unidad',
                        style: TextStyle(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                if (d.packages.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Presentaciones', style: theme.textTheme.titleMedium),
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
                const Divider(height: 32),
                _InfoRow(
                  icon: Icons.warehouse_outlined,
                  label: 'Stock',
                  value: '${formatQty(p.stock)} $unitLabel',
                  highlight: p.stock <= 0 || lowStock,
                  note: p.stock <= 0
                      ? 'Agotado'
                      : lowStock
                      ? 'Stock bajo'
                      : null,
                ),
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
                if (p.barcode != null)
                  _InfoRow(
                    icon: Icons.qr_code,
                    label: 'Código',
                    value: p.barcode!,
                  ),
                _InfoRow(
                  icon: Icons.category_outlined,
                  label: 'Sección',
                  value: '${d.section.icon} ${d.section.name}',
                ),
                _PriceHistory(productId: p.id),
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
          Text('📈 Historial de precios', style: theme.textTheme.titleMedium),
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
          Icon(icon, size: 22, color: highlight ? error : null),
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
