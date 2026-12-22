import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../data/providers.dart';
import 'section_form.dart';
import 'widgets/product_widgets.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(sectionsProvider);
    final cart = ref.watch(cartProvider);
    final alertCount = ref.watch(alertsProvider).value?.total ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('🏪 $kStoreName'),
        actions: [
          IconButton(
            tooltip: 'Alertas',
            onPressed: () => context.push('/alerts'),
            icon: Badge.count(
              count: alertCount,
              isLabelVisible: alertCount > 0,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'order':
                  showReorderSections(context, ref);
                case 'sales':
                  context.push('/sales');
                case 'suppliers':
                  context.push('/suppliers');
                case 'audit':
                  context.push('/audit');
                case 'trash':
                  context.push('/trash');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'sales',
                child: ListTile(
                  leading: Icon(Icons.receipt_long_outlined),
                  title: Text('Ventas del día'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'suppliers',
                child: ListTile(
                  leading: Icon(Icons.local_shipping_outlined),
                  title: Text('Proveedores'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'audit',
                child: ListTile(
                  leading: Icon(Icons.history),
                  title: Text('Registro de movimientos'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'trash',
                child: ListTile(
                  leading: Icon(Icons.delete_outline),
                  title: Text('Papelera'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'order',
                child: ListTile(
                  leading: Icon(Icons.swap_vert),
                  title: Text('Ordenar secciones'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          const _SearchBar(),
          Expanded(
            child: sections.when(
              loading: () => const DelayedLoading(),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (list) => list.isEmpty
                  ? const EmptyState(
                      icon: Icons.category_outlined,
                      message: 'No hay secciones.\nCree una con el botón +',
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 160,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            // Más alto que ancho: deja lugar a nombres de 2 líneas
                            // aunque el celular use letra grande.
                            childAspectRatio: 0.78,
                          ),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final s = list[i];
                        final color = Color(s.section.color);
                        return Material(
                          color: color.withValues(alpha: 0.12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: color.withValues(alpha: 0.5),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () =>
                                context.push('/section/${s.section.id}'),
                            onLongPress: () =>
                                showSectionForm(context, section: s.section),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  // El ícono usa el espacio que sobra y se
                                  // achica solo si falta lugar.
                                  Expanded(
                                    child: FittedBox(
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Text(
                                          s.section.icon,
                                          style: const TextStyle(fontSize: 40),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    s.section.name,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      height: 1.15,
                                    ),
                                  ),
                                  Text(
                                    '${s.productCount} prod.',
                                    maxLines: 1,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: () => context.push('/sale'),
          icon: const Icon(Icons.shopping_cart_outlined),
          label: Text(
            cart.isEmpty
                ? 'Vender'
                : 'Seguir venta · ${formatBs(cartTotal(cart))}',
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showSectionForm(context),
        icon: const Icon(Icons.add),
        label: const Text('Nueva sección'),
      ),
    );
  }
}

/// Barra de búsqueda + botón de escanear. Abre la pantalla de búsqueda.
class _SearchBar extends StatelessWidget {
  const _SearchBar();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: SearchBar(
              hintText: 'Buscar producto…',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(1),
              onTap: () => context.push('/search'),
              // Solo abre la pantalla de búsqueda; no se escribe aquí.
              keyboardType: TextInputType.none,
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            iconSize: 30,
            tooltip: 'Identificar por foto',
            onPressed: () => context.push('/identify'),
            icon: const Icon(Icons.photo_camera),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            iconSize: 30,
            tooltip: 'Escanear código',
            onPressed: () => context.push('/scan'),
            icon: const Icon(Icons.qr_code_scanner),
          ),
        ],
      ),
    );
  }
}
