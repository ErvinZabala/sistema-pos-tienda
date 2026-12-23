import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../data/db/database.dart';
import '../../data/photo_storage.dart';

/// Miniatura de la foto de un producto (o un ícono si no tiene foto).
class PhotoThumb extends StatelessWidget {
  const PhotoThumb(this.relativePath, {super.key, this.size = 56});
  final String? relativePath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.inventory_2_outlined,
        size: size * 0.5,
        color: scheme.onSurfaceVariant,
      ),
    );
    if (relativePath == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: placeholder,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        PhotoStorage.instance.resolve(relativePath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Fila de producto en una lista: foto, nombre, presentación y precio grande.
class ProductTile extends StatelessWidget {
  const ProductTile(
    this.item, {
    super.key,
    this.showSection = false,
    this.onTap,
  });
  final ProductListItem item;

  /// Por defecto abre la ficha del producto.
  final VoidCallback? onTap;
  final bool showSection;

  @override
  Widget build(BuildContext context) {
    final p = item.product;
    final theme = Theme.of(context);
    final subtitle = [
      if (p.brand != null) p.brand!,
      if (p.presentation != null) p.presentation!,
      if (showSection) item.sectionName,
    ].join(' · ');
    // Sin cantidades anotadas no se sabe si queda: no decir "Agotado".
    final outOfStock = p.tracksStock && p.stock <= 0;
    final stock = !p.tracksStock
        ? null
        : outOfStock
        ? 'Agotado'
        : 'Stock: ${formatQty(p.stock)}${p.saleUnit == SaleUnit.kg ? ' kg' : ''}';
    return ListTile(
      leading: PhotoThumb(item.photoPath),
      title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [if (subtitle.isNotEmpty) subtitle, ?stock].join('\n'),
        style: outOfStock ? TextStyle(color: theme.colorScheme.error) : null,
      ),
      isThreeLine: subtitle.isNotEmpty && stock != null,
      trailing: Text(
        formatBs(p.priceCents) + (p.saleUnit == SaleUnit.kg ? '\n/kg' : ''),
        textAlign: TextAlign.right,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.primary,
        ),
      ),
      onTap: onTap ?? () => context.push('/product/${p.id}'),
    );
  }
}

/// Un tamaño con su precio, bien grande.
class SizePriceRow extends StatelessWidget {
  const SizePriceRow({
    super.key,
    required this.product,
    required this.onTap,
    this.selected = false,
  });
  final Product product;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kg = product.saleUnit == SaleUnit.kg;
    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  product.presentation ?? (kg ? 'Por kilo' : 'Precio'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Con letra grande y precios largos se achica, nunca se corta.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${formatBs(product.priceCents)}${kg ? ' /kg' : ''}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mensaje centrado para listas vacías.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: color),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Indicador de carga que solo aparece si la espera pasa de 400 ms.
/// Los datos locales cargan casi al instante; mostrar un círculo por un
/// cuadro y luego el contenido es lo que se ve como "parpadeo".
class DelayedLoading extends StatefulWidget {
  const DelayedLoading({super.key});

  @override
  State<DelayedLoading> createState() => _DelayedLoadingState();
}

class _DelayedLoadingState extends State<DelayedLoading> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) => _visible
      ? const Center(child: CircularProgressIndicator())
      : const SizedBox.shrink();
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? scheme.error : null,
      ),
    );
}
