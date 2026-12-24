import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/db/database.dart';
import '../../data/photo_storage.dart';
import 'section_style.dart';

/// Miniatura de la foto de un producto. Sin foto, muestra el ícono de su
/// sección con su color.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb(
    this.relativePath, {
    super.key,
    this.size = 60,
    this.section,
  });
  final String? relativePath;
  final double size;
  final Section? section;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = section;
    final placeholder = s != null
        ? SectionBadge(icon: s.icon, color: s.color, size: size)
        : Container(
            width: size,
            height: size,
            color: scheme.surfaceContainerHighest,
            child: Icon(
              Icons.image_outlined,
              size: size * 0.45,
              color: scheme.onSurfaceVariant,
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: relativePath == null
          ? placeholder
          : Image.file(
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

/// Precio en etiqueta amarilla, como las del estante.
class PriceTag extends StatelessWidget {
  const PriceTag(this.cents, {super.key, this.unit, this.size = 20});
  final int cents;

  /// Aclaración chica al lado, por ejemplo "/kg".
  final String? unit;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: size * 0.5,
      vertical: size * 0.22,
    ),
    decoration: BoxDecoration(
      color: kPriceYellow,
      borderRadius: BorderRadius.circular(size * 0.42),
    ),
    child: Text.rich(
      TextSpan(
        text: formatBs(cents),
        children: [
          if (unit != null)
            TextSpan(
              text: ' $unit',
              style: TextStyle(
                fontSize: size * 0.65,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
      maxLines: 1,
      style: TextStyle(
        color: kOnPriceYellow,
        fontSize: size,
        height: 1.2,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
    ),
  );
}

/// Tarjeta blanca que agrupa filas.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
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
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: InkWell(
        onTap: onTap ?? () => context.push('/product/${p.id}'),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              PhotoThumb(item.photoPath, section: item.section),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(height: 1.2),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (stock != null)
                      Text(
                        stock,
                        style: TextStyle(
                          color: outOfStock
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: outOfStock ? FontWeight.w700 : null,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: PriceTag(
                      p.priceCents,
                      unit: p.saleUnit == SaleUnit.kg ? '/kg' : null,
                      size: 18,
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: PriceTag(
                      product.priceCents,
                      unit: kg ? '/kg' : null,
                      size: 22,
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
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 44,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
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

/// Mientras [busy], nada de [child] se puede tocar. El aviso sale solo si
/// demora, para que lo rápido no parpadee.
class BusyGuard extends StatelessWidget {
  const BusyGuard({
    super.key,
    required this.busy,
    required this.message,
    required this.child,
  });
  final bool busy;
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (busy) ...[
        const ModalBarrier(dismissible: false),
        Positioned.fill(child: _BusyNotice(message)),
      ],
    ],
  );
}

class _BusyNotice extends StatefulWidget {
  const _BusyNotice(this.message);
  final String message;

  @override
  State<_BusyNotice> createState() => _BusyNoticeState();
}

class _BusyNoticeState extends State<_BusyNotice> {
  bool _show = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_show
      ? const SizedBox.shrink()
      : ColoredBox(
          color: Colors.black38,
          child: Center(
            child: Card(
              margin: const EdgeInsets.all(32),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox.square(
                      dimension: 26,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                    const SizedBox(width: 18),
                    Flexible(
                      child: Text(
                        widget.message,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
}
