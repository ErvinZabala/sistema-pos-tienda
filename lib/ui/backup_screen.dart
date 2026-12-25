import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/account.dart';
import '../data/backup.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/product_recognizer.dart';
import '../data/providers.dart';
import '../data/worker_mode.dart';
import 'audit_screen.dart' show dayLabel;
import 'widgets/product_widgets.dart';

/// Guardar toda la tienda en un archivo y volver a ponerla en un celular.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key, this.path});

  /// Copia abierta desde WhatsApp u otra app.
  final String? path;

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  static const _key = 'last_backup';
  DateTime? _last;
  String? _busy;
  Completer<void>? _covered;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onInactive: () {
        if (_covered?.isCompleted == false) _covered!.complete();
      },
    );
    _loadLast();
    if (widget.path != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(widget.path!));
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _loadLast() async {
    final v = int.tryParse(await ref.read(dbProvider).getSetting(_key) ?? '');
    if (mounted && v != null) {
      setState(() => _last = DateTime.fromMillisecondsSinceEpoch(v));
    }
  }

  Future<void> _run(String message, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = message);
    try {
      await action();
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) {
        showSnack(
          context,
          'No se pudo terminar. Revise si queda espacio en el celular.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<File> _create() async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'copias'),
    );
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final stamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final file = File(p.join(dir.path, 'copia_tienda_$stamp.zip'));
    await Backup.create(
      ref.read(dbProvider),
      file.path,
      photosDir: PhotoStorage.instance.path,
    );
    return file;
  }

  Future<void> _done() async {
    final now = DateTime.now();
    await ref
        .read(dbProvider)
        .saveSetting(_key, '${now.millisecondsSinceEpoch}');
    if (mounted) setState(() => _last = now);
  }

  Future<void> _share() => _run('Preparando la copia…', () async {
    final f = await _create();
    if (!mounted) return;
    _covered = Completer();
    await Future.any([
      SharePlus.instance.share(
        ShareParams(files: [XFile(f.path, mimeType: 'application/zip')]),
      ),
      _covered!.future,
    ]);
    await _done();
  });

  Future<void> _save() => _run('Preparando la copia…', () async {
    final f = await _create();
    if (!mounted) return;
    final saved = await FilePicker.saveFile(
      fileName: p.basename(f.path),
      bytes: await f.readAsBytes(),
      mimeType: 'application/zip',
    );
    if (saved == null) return;
    await _done();
    if (mounted) showSnack(context, 'Copia guardada');
  });

  Future<void> _pick() async {
    final path = (await FilePicker.pickFile())?.path;
    if (path != null && mounted) await _open(path);
  }

  Future<void> _open(String path) async {
    if (ref.read(accountProvider) != null) {
      showSnack(
        context,
        'Esta tienda ya se guarda en la nube: no hace falta restaurar.',
        error: true,
      );
      return;
    }
    BackupInfo? info;
    await _run('Leyendo la copia…', () async => info = await Backup.read(path));
    final i = info;
    if (i == null || !mounted) return;
    final here = (await ref.read(dbProvider).allProductItems()).length;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Restaurar esta copia?'),
        content: Text(
          '${i.storeName.isEmpty ? 'Copia' : i.storeName} del '
          '${DateFormat("d 'de' MMMM yyyy, HH:mm", 'es').format(i.createdAt)}: '
          '${_count(i.products, 'producto')} y ${_count(i.sales, 'venta')}.\n\n'
          '${here == 0 ? 'Se pondrá todo en este celular.' : 'Reemplaza TODO lo '
                    'de este celular (${_count(here, 'producto')}, su stock y '
                    'sus ventas). No se puede deshacer.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run('Restaurando…', () async {
      final db = ref.read(dbProvider);
      await Backup.restore(
        db,
        path,
        photosDir: PhotoStorage.instance.path,
        tempDir: (await getTemporaryDirectory()).path,
      );
      ref.read(cartProvider.notifier).clear();
      ProductRecognizer.ensureFingerprints(db).ignore();
      if (!mounted) return;
      showSnack(context, 'Copia restaurada');
      context.go('/');
    });
  }

  static String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _last;
    return PopScope(
      canPop: _busy == null,
      child: BusyGuard(
        busy: _busy != null,
        message: _busy ?? '',
        child: Scaffold(
          appBar: AppBar(title: const Text('Copia de seguridad')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                'Guarda toda la tienda en un archivo: productos, precios, '
                'fotos, stock, ventas, proveedores y registro.',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 8),
              Text(
                last == null
                    ? 'Todavía no hizo ninguna copia.'
                    : 'Última copia: ${dayLabel(last)}, '
                          '${DateFormat.Hm('es').format(last)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: last == null
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _share,
                icon: const Icon(Icons.share_outlined),
                label: const Text('Enviar copia'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(64, 52),
                ),
                onPressed: _save,
                icon: const Icon(Icons.save_alt),
                label: const Text('Guardar en el celular'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Envíesela a usted por WhatsApp o Drive: si solo queda en este '
                'celular y se pierde, se pierde también la copia. No se la dé '
                'a otros: lleva sus ventas y costos.',
              ),
              if (ref.watch(actorProvider).canCustomize) ...[
                const Divider(height: 40),
                Text('Recuperar', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                const Text(
                  'Para un celular nuevo o si se perdió algo. Antes de cambiar '
                  'nada le mostrará qué trae la copia.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(64, 52),
                  ),
                  onPressed: _pick,
                  icon: const Icon(Icons.restore),
                  label: const Text('Restaurar una copia'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
