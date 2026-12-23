import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/features.dart';
import '../data/providers.dart';
import 'widgets/cart_actions.dart';
import 'widgets/product_widgets.dart';

/// Búsqueda mientras se escribe. Sin tildes ni mayúsculas:
/// "jabon" encuentra "Jabón Bolívar".
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.sectionId, this.forSale = false});
  final String? sectionId;

  /// Buscar para vender: tocar un producto lo agrega a la venta.
  final bool forSale;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _sell(String productId) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final added = await addToCart(context, ref, productId);
    if (added && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final section = widget.sectionId == null
        ? null
        : ref.watch(sectionProvider(widget.sectionId!)).value;
    final hasQuery = _query.trim().isNotEmpty;
    final results = hasQuery
        ? ref.watch(
            searchProvider((query: _query, sectionId: widget.sectionId)),
          )
        : null;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onPrimary,
            fontSize: 18,
          ),
          cursorColor: Theme.of(context).colorScheme.onPrimary,
          decoration: InputDecoration(
            hintText: section == null
                ? 'Buscar producto…'
                : 'Buscar en ${section.name}…',
            hintStyle: TextStyle(
              color: Theme.of(context).colorScheme.onPrimary
                  .withValues(alpha: 0.7),
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        actions: [
          if (hasQuery)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() {
                _controller.clear();
                _query = '';
              }),
            ),
          if (!widget.forSale) ...[
            IconButton(
              tooltip: 'Identificar por foto',
              icon: const Icon(Icons.photo_camera),
              onPressed: () => context.pushReplacement('/identify'),
            ),
            if (kUseBarcodes)
              IconButton(
                tooltip: 'Escanear código',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () => context.pushReplacement('/scan'),
              ),
          ],
        ],
      ),
      body: !hasQuery
          ? const EmptyState(
              icon: Icons.search,
              message: 'Escriba el nombre o la marca del producto',
            )
          : results!.when(
              loading: () => const DelayedLoading(),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (items) => items.isEmpty
                  ? EmptyState(
                      icon: Icons.search_off,
                      message: 'No se encontró "$_query"',
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) => ProductTile(
                        items[i],
                        showSection: widget.sectionId == null,
                        onTap: widget.forSale
                            ? () => _sell(items[i].product.id)
                            : null,
                      ),
                    ),
            ),
    );
  }
}
