import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/account.dart';
import '../data/update_check.dart';
import '../data/worker_mode.dart';
import 'section_form.dart';
import 'widgets/product_widgets.dart';

/// Todo lo que no es de todos los días, agrupado.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final actor = ref.watch(actorProvider);
    final access = ref.watch(workerModeProvider);
    final hasCloud = ref.watch(cloudProvider) != null;
    final account = ref.watch(accountProvider);

    Widget group(String title, List<(IconData, String, VoidCallback)> items) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            SoftCard(
              children: [
                for (final (i, (icon, label, onTap)) in items.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    leading: Icon(icon),
                    title: Text(label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: onTap,
                  ),
                ],
              ],
            ),
          ],
        );
    (IconData, String, VoidCallback) go(
      IconData icon,
      String label,
      String path,
    ) => (icon, label, () => context.push(path));

    return Scaffold(
      appBar: AppBar(title: const Text('Más opciones')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ref.watch(canUnlockProvider))
              group('Este celular está en modo trabajador', [
                go(Icons.lock_open, 'Entrar con PIN', '/unlock'),
              ]),
            if (access == Access.unlocked)
              group('Entró con el PIN', [
                (
                  Icons.lock_outline,
                  'Volver a trabajador',
                  () {
                    ref.read(workerModeProvider.notifier).lock();
                    context.go('/');
                  },
                ),
              ]),
            if (actor.canEdit) ...[
              group('Productos', [
                go(Icons.sell_outlined, 'Cambiar precios', '/prices'),
                go(Icons.search_off, 'Lo que no encontraron', '/missing'),
                (
                  Icons.swap_vert,
                  'Ordenar secciones',
                  () => showReorderSections(context, ref),
                ),
                go(Icons.delete_outline, 'Papelera', '/trash'),
              ]),
              group('Control', [
                go(Icons.receipt_long_outlined, 'Ventas del día', '/sales'),
                go(Icons.local_shipping_outlined, 'Proveedores', '/suppliers'),
                go(
                  Icons.history,
                  actor.canCustomize
                      ? 'Registro de movimientos'
                      : 'Mis cambios',
                  '/audit',
                ),
              ]),
              group('Pasar y guardar', [
                go(Icons.upload_outlined, 'Enviar productos', '/send'),
                go(Icons.download_outlined, 'Recibir productos', '/receive'),
                go(Icons.save_outlined, 'Copia de seguridad', '/backup'),
              ]),
            ],
            if (actor.canEdit || (hasCloud && access != Access.worker))
              group('Tienda', [
                if (hasCloud && access != Access.worker)
                  go(Icons.person_outline, 'Mi cuenta', '/account'),
                if (account != null && actor.canCustomize)
                  go(Icons.group_outlined, 'Cuentas de la tienda', '/members'),
                if (actor.canEdit)
                  go(Icons.badge_outlined, 'Modo trabajador', '/worker'),
                if (actor.canCustomize)
                  go(Icons.storefront, 'Personalizar', '/customize'),
              ]),
            const SizedBox(height: 20),
            Text(
              'Versión $kAppVersion',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
