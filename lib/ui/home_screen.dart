import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/features.dart';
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
            tooltip: 'Vender',
            onPressed: () => context.push('/sale'),
            icon: Badge.count(
              count: cart.length,
              isLabelVisible: cart.isNotEmpty,
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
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
          const _LookupButtons(),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showSectionForm(context),
        icon: const Icon(Icons.add),
        label: const Text('Nueva sección'),
      ),
    );
  }
}

/// Las dos formas de saber un precio, en grande: es para lo que más se usa
/// la app, y quien la abre por primera vez tiene que entenderla al toque.
class _LookupButtons extends StatelessWidget {
  const _LookupButtons();

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
    Widget content(IconData icon, String text) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 36),
        const SizedBox(height: 4),
        Text(text, textAlign: TextAlign.center, maxLines: 1),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '¿Cuánto cuesta?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: style,
                  onPressed: () => context.push('/identify'),
                  child: content(Icons.photo_camera, 'Sacar foto'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonal(
                  style: style,
                  onPressed: () => context.push('/search'),
                  child: content(Icons.search, 'Buscar'),
                ),
              ),
              if (kUseBarcodes) ...[
                const SizedBox(width: 12),
                IconButton.filledTonal(
                  iconSize: 30,
                  tooltip: 'Escanear código',
                  onPressed: () => context.push('/scan'),
                  icon: const Icon(Icons.qr_code_scanner),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
