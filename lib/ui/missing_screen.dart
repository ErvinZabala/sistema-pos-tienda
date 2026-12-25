import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/providers.dart';
import 'audit_screen.dart' show dayLabel;
import 'widgets/product_widgets.dart';

/// Botón para avisar que un producto no está registrado.
class ReportMissing extends ConsumerStatefulWidget {
  const ReportMissing({super.key, this.query, this.photo});
  final String? query;
  final String? photo;

  @override
  ConsumerState<ReportMissing> createState() => _ReportMissingState();
}

class _ReportMissingState extends ConsumerState<ReportMissing> {
  bool _sent = false;

  Future<void> _report() async {
    if (_sent) return;
    setState(() => _sent = true);
    // La pantalla de la cámara borra su foto al salir: se guarda otra.
    final photo = widget.photo == null
        ? null
        : await PhotoStorage.instance.duplicate(widget.photo!);
    await ref
        .read(dbProvider)
        .reportMissing(query: widget.query, photoPath: photo);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52)),
      onPressed: _sent ? null : _report,
      icon: Icon(_sent ? Icons.check : Icons.playlist_add),
      label: Text(_sent ? 'Anotado para registrarlo' : 'Anotar que falta'),
    ),
  );
}

/// Lo que buscaron y no estaba, para registrarlo.
class MissingScreen extends ConsumerWidget {
  const MissingScreen({super.key});

  Future<void> _register(BuildContext context, MissedLookup m) async {
    // El formulario borra su foto si no se guarda: se le da una copia.
    final file = m.photoPath == null
        ? null
        : PhotoStorage.instance.resolve(m.photoPath!);
    final photo = file != null && file.existsSync()
        ? await PhotoStorage.instance.duplicate(m.photoPath!)
        : null;
    if (!context.mounted) return;
    context.push(
      Uri(
        path: '/product/new',
        queryParameters: {'missed': m.id, 'name': ?m.query, 'photo': ?photo},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(missedProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Lo que no encontraron')),
      body: list == null
          ? const DelayedLoading()
          : list.isEmpty
          ? const EmptyState(
              icon: Icons.task_alt,
              message:
                  'Nada pendiente.\n\nCuando alguien busque un producto que no '
                  'está y toque "Anotar que falta", aparecerá aquí.',
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (_, i) {
                final m = list[i];
                return ListTile(
                  key: ValueKey(m.id),
                  leading: m.photoPath == null
                      ? const Icon(Icons.search)
                      : PhotoThumb(m.photoPath, size: 52),
                  title: Text(m.query ?? 'Buscado con una foto'),
                  subtitle: Text(
                    '${m.actorName} · ${dayLabel(m.at)}, '
                    '${DateFormat.Hm('es').format(m.at)}\n'
                    'Toque para registrarlo',
                  ),
                  trailing: IconButton(
                    tooltip: 'Quitar de la lista',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      final photo = await ref
                          .read(dbProvider)
                          .closeMissed(m.id);
                      if (photo != null) PhotoStorage.instance.remove(photo);
                    },
                  ),
                  onTap: () => _register(context, m),
                );
              },
            ),
    );
  }
}
