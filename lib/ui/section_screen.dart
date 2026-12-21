import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import 'section_form.dart';
import 'widgets/product_widgets.dart';

class SectionScreen extends ConsumerWidget {
  const SectionScreen({super.key, required this.sectionId});
  final String sectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(sectionProvider(sectionId)).value;
    final productsAsync = ref.watch(sectionProductsProvider(sectionId));
    return Scaffold(
      appBar: AppBar(
        title: Text(section == null ? '' : '${section.icon} ${section.name}'),
        actions: [
          IconButton(
            tooltip: 'Buscar en esta sección',
            icon: const Icon(Icons.search),
            onPressed: () => context.push('/search?section=$sectionId'),
          ),
          if (section != null)
            IconButton(
              tooltip: 'Editar sección',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                await showSectionForm(context, section: section);
                // Si la sección se eliminó, volver al inicio.
                final still = ref.read(sectionProvider(sectionId)).value;
                if (context.mounted && still?.deletedAt != null) context.pop();
              },
            ),
        ],
      ),
      body: productsAsync.when(
        loading: () => const DelayedLoading(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (items) => items.isEmpty
            ? const EmptyState(
                icon: Icons.inventory_2_outlined,
                message:
                    'Esta sección no tiene productos.\n'
                    'Agregue uno con el botón de abajo.',
              )
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => ProductTile(items[i]),
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/product/new?section=$sectionId'),
        icon: const Icon(Icons.add),
        label: const Text('Agregar producto'),
      ),
    );
  }
}
