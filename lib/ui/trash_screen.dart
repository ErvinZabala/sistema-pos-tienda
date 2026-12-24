import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

/// Papelera: secciones y productos eliminados, con botón para recuperarlos.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(deletedProductsProvider);
    final sections = ref.watch(deletedSectionsProvider);
    final sectionNames = ref.watch(allSectionNamesProvider).value ?? const {};

    if (products.isLoading || sections.isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Papelera')),
        body: const DelayedLoading(),
      );
    }
    final ps = products.value ?? const <Product>[];
    final ss = sections.value ?? const <Section>[];

    Future<void> restore(Future<void> Function() action, String name) async {
      try {
        await action();
        if (context.mounted) showSnack(context, '"$name" recuperado');
      } on DbValidationException catch (e) {
        if (context.mounted) showSnack(context, e.message, error: true);
      }
    }

    final db = ref.read(dbProvider);
    final fmt = DateFormat("d MMM, HH:mm", 'es');
    return Scaffold(
      appBar: AppBar(title: const Text('Papelera')),
      body: ps.isEmpty && ss.isEmpty
          ? const EmptyState(
              icon: Icons.delete_outline,
              message: 'La papelera está vacía.',
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (ss.isNotEmpty) const _Header('Secciones'),
                for (final s in ss)
                  ListTile(
                    leading: SectionBadge(icon: s.icon, color: s.color),
                    title: Text(s.name),
                    subtitle: Text('Eliminada ${fmt.format(s.deletedAt!)}'),
                    trailing: TextButton.icon(
                      icon: const Icon(Icons.restore),
                      label: const Text('Recuperar'),
                      onPressed: () =>
                          restore(() => db.restoreSection(s.id), s.name),
                    ),
                  ),
                if (ps.isNotEmpty) const _Header('Productos'),
                for (final p in ps)
                  ListTile(
                    title: Text(p.fullName),
                    subtitle: Text(
                      '${formatBs(p.priceCents)} · '
                      '${sectionNames[p.sectionId] ?? ''}\n'
                      'Eliminado ${fmt.format(p.deletedAt!)}',
                    ),
                    isThreeLine: true,
                    trailing: TextButton.icon(
                      icon: const Icon(Icons.restore),
                      label: const Text('Recuperar'),
                      onPressed: () =>
                          restore(() => db.restoreProduct(p.id), p.fullName),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
