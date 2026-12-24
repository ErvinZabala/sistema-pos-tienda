import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/features.dart';
import '../core/theme.dart';
import '../data/account.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'section_form.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(sectionsProvider);
    final theme = Theme.of(context);
    final storeName = ref.watch(storeNameProvider);
    final hasCloud = ref.watch(cloudProvider) != null;
    final cart = ref.watch(cartProvider);
    final alertCount = ref.watch(alertsProvider).value?.total ?? 0;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: Colors.white,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            // Vacío mientras carga, para que no se vea un nombre y luego otro.
            title: Text(
              storeName.hasValue ? storeName.value ?? kDefaultStoreName : '',
              overflow: TextOverflow.ellipsis,
            ),
            titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
              color: Colors.white,
            ),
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
                    case 'account':
                      context.push('/account');
                    case 'customize':
                      context.push('/customize');
                    case 'send':
                      context.push('/send');
                    case 'receive':
                      context.push('/receive');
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
                itemBuilder: (_) => [
                  if (hasCloud)
                    const PopupMenuItem(
                      value: 'account',
                      child: ListTile(
                        leading: Icon(Icons.person_outline),
                        title: Text('Mi cuenta'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  const PopupMenuItem(
                    value: 'send',
                    child: ListTile(
                      leading: Icon(Icons.upload_outlined),
                      title: Text('Enviar productos'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'receive',
                    child: ListTile(
                      leading: Icon(Icons.download_outlined),
                      title: Text('Recibir productos'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'sales',
                    child: ListTile(
                      leading: Icon(Icons.receipt_long_outlined),
                      title: Text('Ventas del día'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'suppliers',
                    child: ListTile(
                      leading: Icon(Icons.local_shipping_outlined),
                      title: Text('Proveedores'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'audit',
                    child: ListTile(
                      leading: Icon(Icons.history),
                      title: Text('Registro de movimientos'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'trash',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Papelera'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'order',
                    child: ListTile(
                      leading: Icon(Icons.swap_vert),
                      title: Text('Ordenar secciones'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'customize',
                    child: ListTile(
                      leading: Icon(Icons.storefront),
                      title: Text('Personalizar'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SliverToBoxAdapter(child: _Lookup()),
          if (storeName.hasValue && storeName.value == null)
            SliverToBoxAdapter(
              child: Card(
                margin: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                child: ListTile(
                  leading: Icon(
                    Icons.storefront,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('Póngale nombre a su tienda'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/customize'),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Secciones',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => showSectionForm(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Nueva'),
                  ),
                ],
              ),
            ),
          ),
          sections.when(
            loading: () => const SliverFillRemaining(child: DelayedLoading()),
            error: (e, _) =>
                SliverFillRemaining(child: Center(child: Text('Error: $e'))),
            data: (list) => list.isEmpty
                ? const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.category_outlined,
                      message: 'No hay secciones.\nCree una con el botón Nueva',
                    ),
                  )
                : SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        // Crece con la letra del celular: entran 2 líneas.
                        mainAxisExtent:
                            44 + MediaQuery.textScalerOf(context).scale(66),
                      ),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _SectionCard(list[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Una sección: su color, su nombre y su ícono grande en la esquina.
class _SectionCard extends StatelessWidget {
  const _SectionCard(this.item);
  final SectionWithCount item;

  @override
  Widget build(BuildContext context) {
    final s = item.section;
    final tones = sectionTones(s.color);
    final n = item.productCount;
    return Material(
      color: tones.soft,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/section/${s.id}'),
        onLongPress: () => showSectionForm(context, section: s),
        child: Stack(
          children: [
            Positioned(
              right: 10,
              bottom: 8,
              child: Icon(sectionIcon(s.icon), size: 52, color: tones.strong),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        s.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: tones.ink,
                        ),
                      ),
                    ),
                    Text(
                      n == 0
                          ? 'Vacía'
                          : n == 1
                          ? '1 producto'
                          : '$n productos',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tones.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Las dos formas de saber un precio, en grande: es para lo que más se usa
/// la app, y quien la abre por primera vez tiene que entenderla al toque.
class _Lookup extends StatelessWidget {
  const _Lookup();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '¿Cuánto cuesta?',
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(color: Colors.white),
          ),
          Text(
            'Saque una foto al producto y vea su precio',
            style: TextStyle(
              fontSize: 15,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kPriceYellow,
              foregroundColor: kOnPriceYellow,
              minimumSize: const Size(64, 68),
              iconSize: 30,
              textStyle: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: 21, fontWeight: FontWeight.w800),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: () => context.push('/identify'),
            icon: const Icon(Icons.photo_camera_rounded),
            label: const Text('Sacar foto'),
          ),
          const SizedBox(height: 10),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/search'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Buscar por nombre',
                        style: TextStyle(
                          fontSize: 17,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (kUseBarcodes) ...[
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: () => context.push('/scan'),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Escanear código'),
            ),
          ],
        ],
      ),
    );
  }
}
