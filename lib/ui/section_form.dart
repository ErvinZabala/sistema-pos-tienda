import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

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

/// Abre la pantalla para crear o editar una sección.
/// Es una pantalla completa (igual que "Nuevo producto"): el teclado sube
/// fluido, a diferencia de una hoja inferior.
Future<void> showSectionForm(BuildContext context, {Section? section}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SectionFormScreen(section: section),
      ),
    );

class SectionFormScreen extends ConsumerStatefulWidget {
  const SectionFormScreen({super.key, this.section});
  final Section? section;

  @override
  ConsumerState<SectionFormScreen> createState() => _SectionFormScreenState();
}

class _SectionFormScreenState extends ConsumerState<SectionFormScreen> {
  late final _name = TextEditingController(text: widget.section?.name);
  late String _icon = widget.section?.icon ?? 'basket';
  late int _color = widget.section?.color ?? _colors.first;
  bool _saving = false;

  bool get _editing => widget.section != null;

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
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Editar sección' : 'Nueva sección'),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'Eliminar sección',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          TextField(
            controller: _name,
            // El teclado aparece solo al tocar el campo.
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nombre *'),
          ),
          const SizedBox(height: 20),
          Text('Ícono', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _IconPicker(
            selected: _icon,
            color: _color,
            onChanged: (i) => setState(() => _icon = i),
          ),
          const SizedBox(height: 20),
          Text('Color', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _ColorPicker(
            selected: _color,
            onChanged: (c) => setState(() => _color = c),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Guardar'),
          ),
        ),
      ),
    );
  }
}

class _IconPicker extends StatelessWidget {
  const _IconPicker({
    required this.selected,
    required this.color,
    required this.onChanged,
  });
  final int color;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final key = sectionIconKey(selected);
    final tones = sectionTones(color);
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: GridView.extent(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        maxCrossAxisExtent: 64,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final MapEntry(key: k, value: (icon, label))
              in sectionIcons.entries)
            Tooltip(
              message: label,
              child: Material(
                color: k == key ? tones.strong : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: k == key ? tones.strong : scheme.outlineVariant,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(k),
                  child: Icon(
                    icon,
                    size: 28,
                    semanticLabel: label,
                    color: k == key ? Colors.white : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.selected, required this.onChanged});
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final c in _colors)
            GestureDetector(
              onTap: () => onChanged(c),
              child: CircleAvatar(
                radius: 20,
                backgroundColor: sectionTones(c).strong,
                child: selected == c
                    ? const Icon(Icons.check, color: Colors.white)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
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
                    leading: SectionBadge(icon: s.icon, color: s.color),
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
