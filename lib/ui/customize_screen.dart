import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/account.dart';
import '../data/cloud.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

/// Lo que cada tienda adapta a su gusto. Por ahora, su nombre.
class CustomizeScreen extends ConsumerStatefulWidget {
  const CustomizeScreen({super.key});

  @override
  ConsumerState<CustomizeScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends ConsumerState<CustomizeScreen> {
  late final _name = TextEditingController(
    text: ref.read(storeNameProvider).value ?? '',
  );
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(accountProvider.notifier).renameStore(_name.text);
      if (!mounted) return;
      showSnack(context, 'Nombre guardado');
      context.pop();
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } on CloudException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Personalizar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Así se verá en el inicio.
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset('assets/logo.png', width: 56, height: 56),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: _name,
                    builder: (_, v, _) => Text(
                      v.text.trim().isEmpty ? kDefaultStoreName : v.text.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            maxLength: AppDatabase.maxStoreName,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nombre de su tienda',
              hintText: 'Ej. Tienda Doña Rosa',
            ),
          ),
          Text(
            'Aparece arriba en el inicio. Puede cambiarlo cuando quiera.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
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
