import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

/// Número para wa.me: solo dígitos y con código de país.
/// Los números bolivianos tienen 8 dígitos; se les agrega 591.
String whatsappNumber(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return digits.length == 8 ? '591$digits' : digits;
}

Future<void> _open(BuildContext context, Uri uri) async {
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    showSnack(context, 'No se pudo abrir', error: true);
  }
}

class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppliers = ref.watch(suppliersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Proveedores')),
      body: suppliers.when(
        loading: () => const DelayedLoading(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (list) => list.isEmpty
            ? const EmptyState(
                icon: Icons.local_shipping_outlined,
                message: 'No hay proveedores.\nAgregue uno con el botón +',
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  for (final s in list)
                    ListTile(
                      title: Text(s.name),
                      subtitle: s.phone == null && s.note == null
                          ? null
                          : Text(
                              [s.phone, s.note].whereType<String>().join('\n'),
                            ),
                      onTap: () =>
                          SupplierFormScreen.open(context, supplier: s),
                      trailing: s.phone == null
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Llamar',
                                  icon: const Icon(Icons.call),
                                  onPressed: () => _open(
                                    context,
                                    Uri(scheme: 'tel', path: s.phone),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'WhatsApp',
                                  icon: const Icon(Icons.chat),
                                  onPressed: () => _open(
                                    context,
                                    Uri.https(
                                      'wa.me',
                                      '/${whatsappNumber(s.phone!)}',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                ],
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => SupplierFormScreen.open(context),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo proveedor'),
      ),
    );
  }
}

class SupplierFormScreen extends ConsumerStatefulWidget {
  const SupplierFormScreen({super.key, this.supplier});
  final Supplier? supplier;

  /// Devuelve el id del proveedor guardado (null si se canceló).
  static Future<String?> open(BuildContext context, {Supplier? supplier}) =>
      Navigator.of(context).push(
        MaterialPageRoute<String>(
          builder: (_) => SupplierFormScreen(supplier: supplier),
        ),
      );

  @override
  ConsumerState<SupplierFormScreen> createState() => _SupplierFormScreenState();
}

class _SupplierFormScreenState extends ConsumerState<SupplierFormScreen> {
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _phone = TextEditingController(text: widget.supplier?.phone);
  late final _note = TextEditingController(text: widget.supplier?.note);
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final id = await ref
          .read(dbProvider)
          .saveSupplier(
            id: widget.supplier?.id,
            name: _name.text,
            phone: _phone.text,
            note: _note.text,
          );
      if (mounted) Navigator.pop(context, id);
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final s = widget.supplier!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar proveedor?'),
        content: Text(
          'Se eliminará "${s.name}". Puede recuperarlo desde el registro de movimientos.',
        ),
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
    if (ok != true) return;
    await ref.read(dbProvider).deleteSupplier(s.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.supplier != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Editar proveedor' : 'Nuevo proveedor'),
        actions: [
          if (editing)
            IconButton(
              tooltip: 'Eliminar proveedor',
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
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nombre *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Teléfono'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Nota',
              hintText: 'Ej. Trae lácteos, pasa los martes',
            ),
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
