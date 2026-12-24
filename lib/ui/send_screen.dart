import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/text_utils.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

enum _What { all, section, recent, chosen }

/// Enviar productos a otro celular por archivo, sin internet.
class SendScreen extends ConsumerStatefulWidget {
  const SendScreen({super.key});

  @override
  ConsumerState<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends ConsumerState<SendScreen> {
  List<ProductListItem>? _items;
  _What _what = _What.all;
  String? _sectionId;
  int _days = 1;
  Set<String> _recent = {};
  Set<String> _chosen = {};
  bool _photos = true;
  bool _busy = false;

  /// Avisa cuando la app pasa atrás porque se abrió el menú de compartir.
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
    _load();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final items = await ref.read(dbProvider).allProductItems();
    items.sort(
      (a, b) =>
          normalize(a.product.fullName)
              .compareTo(normalize(b.product.fullName)),
    );
    if (!mounted) return;
    setState(() => _items = items);
    await _loadRecent();
  }

  Future<void> _loadRecent() async {
    final now = DateTime.now();
    // "Hoy" es desde la medianoche.
    final since = DateTime(now.year, now.month, now.day - (_days - 1));
    final ids = await ref.read(dbProvider).productIdsChangedSince(since);
    if (mounted) setState(() => _recent = ids);
  }

  Set<String> get _ids => switch (_what) {
    _What.all => {for (final i in _items!) i.product.id},
    _What.section => {
      for (final i in _items!)
        if (i.section.id == _sectionId) i.product.id,
    },
    _What.recent => _recent,
    _What.chosen => _chosen,
  };

  Future<File> _create() async {
    final transfer = await ref
        .read(dbProvider)
        .buildTransfer(_ids, withPhotos: _photos);
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'envios'),
    );
    // Los envíos anteriores ya no hacen falta.
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final stamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final file = File(p.join(dir.path, 'productos_$stamp.zip'));
    await transfer.write(file.path, photosDir: PhotoStorage.instance.path);
    return file;
  }

  Future<void> _run(Future<void> Function(File file) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _create();
      // Si salió de la pantalla mientras se preparaba, ya no se envía.
      if (mounted) await action(file);
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) {
        showSnack(
          context,
          'No se pudo crear el archivo. Revise si queda espacio en el celular.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// El bloqueo dura hasta que se abre el menú, no hasta que termina el envío.
  Future<void> _share() => _run((f) {
    _covered = Completer();
    return Future.any([
      SharePlus.instance.share(
        ShareParams(files: [XFile(f.path, mimeType: 'application/zip')]),
      ),
      _covered!.future,
    ]);
  });

  Future<void> _saveCopy() => _run((f) async {
    final saved = await FilePicker.saveFile(
      fileName: p.basename(f.path),
      bytes: await f.readAsBytes(),
      mimeType: 'application/zip',
    );
    if (saved != null && mounted) showSnack(context, 'Copia guardada');
  });

  Future<void> _pick() async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute<Set<String>>(
        builder: (_) => _PickProducts(items: _items!, selected: _chosen),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _chosen = result;
        _what = _What.chosen;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Enviar productos')),
        body: const DelayedLoading(),
      );
    }
    if (items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Enviar productos')),
        body: const EmptyState(
          icon: Icons.upload_file_outlined,
          message: 'Todavía no hay productos para enviar.',
        ),
      );
    }
    final theme = Theme.of(context);
    final sections = {for (final i in items) i.section.id: i.section};
    final n = _ids.length;
    return BusyGuard(
      busy: _busy,
      message: 'Preparando el archivo…',
      child: Scaffold(
        appBar: AppBar(title: const Text('Enviar productos')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text('¿Qué quiere enviar?', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            RadioGroup<_What>(
              groupValue: _what,
              onChanged: (v) {
                if (v == _What.chosen && _chosen.isEmpty) {
                  _pick();
                } else {
                  setState(() => _what = v!);
                }
              },
              child: SoftCard(
                children: [
                  RadioListTile(
                    value: _What.all,
                    title: const Text('Todo'),
                    subtitle: Text(_count(items.length)),
                  ),
                  const Divider(),
                  const RadioListTile(
                    value: _What.section,
                    title: Text('Una sección'),
                  ),
                  if (_what == _What.section)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _sectionId,
                        decoration: const InputDecoration(labelText: 'Sección'),
                        items: [
                          for (final s in sections.values)
                            DropdownMenuItem(
                              value: s.id,
                              child: Row(
                                children: [
                                  SectionBadge(
                                    icon: s.icon,
                                    color: s.color,
                                    size: 32,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      s.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _sectionId = v),
                      ),
                    ),
                  const Divider(),
                  const RadioListTile(
                    value: _What.recent,
                    title: Text('Solo lo nuevo'),
                    subtitle: Text('Productos nuevos o cambiados'),
                  ),
                  if (_what == _What.recent)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final (d, label) in const [
                            (1, 'Hoy'),
                            (7, '7 días'),
                            (30, '30 días'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _days == d,
                              onSelected: (_) {
                                setState(() => _days = d);
                                _loadRecent();
                              },
                            ),
                        ],
                      ),
                    ),
                  const Divider(),
                  RadioListTile(
                    value: _What.chosen,
                    title: const Text('Elegir productos'),
                    subtitle: _chosen.isEmpty
                        ? null
                        : Text(_count(_chosen.length)),
                    secondary: _what != _What.chosen
                        ? null
                        : TextButton(
                            onPressed: _pick,
                            child: const Text('Cambiar'),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SoftCard(
              children: [
                SwitchListTile(
                  value: _photos,
                  onChanged: (v) => setState(() => _photos = v),
                  title: const Text('Con fotos'),
                  subtitle: Text(
                    _photos
                        ? 'El otro celular verá las fotos'
                        : 'Pesa mucho menos. Igual podrá reconocer por foto',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Se envían nombres, tamaños, precios y secciones. No se envían '
              'el stock, las ventas, los proveedores ni los costos.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: n == 0 ? null : _share,
                  icon: const Icon(Icons.share),
                  label: Text(
                    n == 0 ? 'Nada para enviar' : 'Enviar ${_count(n)}',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(64, 50),
                  ),
                  onPressed: n == 0 ? null : _saveCopy,
                  icon: const Icon(Icons.save_alt),
                  label: const Text('Guardar en el celular'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _count(int n) => n == 1 ? '1 producto' : '$n productos';

/// Lista con casillas para elegir productos.
class _PickProducts extends StatefulWidget {
  const _PickProducts({required this.items, required this.selected});
  final List<ProductListItem> items;
  final Set<String> selected;

  @override
  State<_PickProducts> createState() => _PickProductsState();
}

class _PickProductsState extends State<_PickProducts> {
  late final _selected = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = normalize(_query).split(' ');
    final shown = [
      for (final i in widget.items)
        if (words.every(i.product.searchText.contains)) i,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Elegir productos')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Buscar',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final it = shown[i];
                return CheckboxListTile(
                  value: _selected.contains(it.product.id),
                  secondary: PhotoThumb(
                    it.photoPath,
                    section: it.section,
                    size: 48,
                  ),
                  title: Text(it.product.fullName),
                  subtitle: Text(it.sectionName),
                  onChanged: (v) => setState(
                    () => v!
                        ? _selected.add(it.product.id)
                        : _selected.remove(it.product.id),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.pop(context, _selected),
            child: Text(
              _selected.isEmpty
                  ? 'Marque los productos'
                  : 'Listo: ${_count(_selected.length)}',
            ),
          ),
        ),
      ),
    );
  }
}
