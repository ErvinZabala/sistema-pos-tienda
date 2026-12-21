import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

const _icons = [
  '🍚',
  '🥛',
  '🥤',
  '🧴',
  '🧼',
  '🍬',
  '🍞',
  '🌭',
  '🧂',
  '🏠',
  '🥚',
  '🍪',
  '🧃',
  '🍺',
  '🧻',
  '🪥',
  '🍝',
  '🥫',
  '🫒',
  '☕',
  '🍫',
  '🧀',
  '🍗',
  '🐶',
  '👶',
  '💊',
  '🔋',
  '🕯️',
  '🧹',
  '📦',
];

const _colors = [
  0xFFFF8F00,
  0xFF1E88E5,
  0xFFE53935,
  0xFF00ACC1,
  0xFF8E24AA,
  0xFFD81B60,
  0xFF8D6E63,
  0xFFF4511E,
  0xFF7CB342,
  0xFF546E7A,
  0xFF3949AB,
  0xFF00897B,
  0xFFFDD835,
  0xFF6D4C41,
];

/// Hoja inferior para crear o editar una sección.
Future<void> showSectionForm(BuildContext context, {Section? section}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SectionForm(section: section),
  );
}

class _SectionForm extends ConsumerStatefulWidget {
  const _SectionForm({this.section});
  final Section? section;

  @override
  ConsumerState<_SectionForm> createState() => _SectionFormState();
}

class _SectionFormState extends ConsumerState<_SectionForm> {
  late final _name = TextEditingController(text: widget.section?.name);
  late String _icon = widget.section?.icon ?? '📦';
  late int _color = widget.section?.color ?? _colors.first;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref
          .read(dbProvider)
          .saveSection(
            id: widget.section?.id,
            name: _name.text,
            icon: _icon,
            color: _color,
          );
      if (mounted) Navigator.pop(context);
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar sección?'),
        content: Text('Se eliminará "${widget.section!.name}".'),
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
    if (ok != true || !mounted) return;
    try {
      await ref.read(dbProvider).deleteSection(widget.section!.id);
      if (mounted) Navigator.pop(context);
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.section != null;
    // El contenido se arma UNA vez; solo _KeyboardSpace se actualiza en cada
    // cuadro mientras sube el teclado (antes se rehacían los 30 íconos y
    // 14 colores en cada cuadro y la animación se trababa).
    return _KeyboardSpace(
      child: RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  editing ? 'Editar sección' : 'Nueva sección',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  // Sin autofocus: el teclado aparece solo al tocar el campo.
                  autofocus: false,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                ),
                const SizedBox(height: 16),
                const Text('Ícono'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final i in _icons)
                      ChoiceChip(
                        label: Text(i, style: const TextStyle(fontSize: 22)),
                        selected: _icon == i,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _icon = i),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Color'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in _colors)
                      GestureDetector(
                        onTap: () => setState(() => _color = c),
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(c),
                          child: _color == c
                              ? const Icon(Icons.check, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Guardar'),
                ),
                if (editing) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Eliminar sección'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Deja lugar para el teclado. Es el único widget que depende de su altura,
/// así que es lo único que se reconstruye mientras el teclado se anima.
class _KeyboardSpace extends StatelessWidget {
  const _KeyboardSpace({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

/// Diálogo para cambiar el orden de las secciones arrastrando.
Future<void> showReorderSections(BuildContext context, WidgetRef ref) async {
  final list = await ref.read(dbProvider).allSections();
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (c) {
      final items = [...list];
      return StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Ordenar secciones'),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: ReorderableListView(
              onReorderItem: (from, to) => setState(() {
                items.insert(to, items.removeAt(from));
              }),
              children: [
                for (final s in items)
                  ListTile(
                    key: ValueKey(s.id),
                    leading: Text(s.icon, style: const TextStyle(fontSize: 24)),
                    title: Text(s.name),
                    trailing: const Icon(Icons.drag_handle),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                await ref
                    .read(dbProvider)
                    .reorderSections(items.map((s) => s.id).toList());
                if (c.mounted) Navigator.pop(c);
              },
              child: const Text('Guardar orden'),
            ),
          ],
        ),
      );
    },
  );
}
