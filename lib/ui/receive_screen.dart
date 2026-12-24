import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/product_recognizer.dart';
import '../data/providers.dart';
import '../data/transfer_file.dart';
import 'widgets/product_widgets.dart';

/// Recibir productos de un archivo: primero muestra qué cambia y no guarda
/// nada hasta que la persona lo confirma.
class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen({super.key, this.path});

  /// Archivo ya elegido (si no, se pide).
  final String? path;

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen> {
  String? _path;
  TransferFile? _file;
  List<IncomingItem> _items = [];
  final _selected = <IncomingItem>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.path != null) _open(widget.path!);
  }

  Future<void> _pick() async {
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path != null && mounted) await _open(path);
  }

  Future<void> _open(String path) async {
    setState(() => _busy = true);
    try {
      final file = await TransferFile.read(path);
      final items = await ref.read(dbProvider).compareTransfer(file);
      if (!mounted) return;
      setState(() {
        _path = path;
        _file = file;
        _items = items;
        _selected
          ..clear()
          ..addAll(items.where((i) => i.suggested));
      });
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final db = ref.read(dbProvider);
    try {
      await db.applyTransfer(
        _file!,
        // En el orden del archivo.
        [
          for (final i in _items)
            if (_selected.contains(i)) i,
        ],
        filePath: _path!,
        photosDir: PhotoStorage.instance.path,
      );
      ProductRecognizer.ensureFingerprints(db).ignore();
      if (!mounted) return;
      final n = _selected.length;
      showSnack(
        context,
        n == 1 ? '1 producto guardado' : '$n productos guardados',
      );
      context.go('/');
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) {
        showSnack(
          context,
          'No se pudo guardar. No se cambió ningún producto.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _mark(Iterable<IncomingItem> items) => setState(() {
    _selected
      ..clear()
      ..addAll(items);
  });

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Recibir productos')),
        body: _busy
            ? const DelayedLoading()
            : const EmptyState(
                icon: Icons.download_outlined,
                message:
                    'Elija el archivo que le enviaron.\n\n'
                    'Antes de guardar verá qué productos son nuevos y '
                    'cuáles cambian de precio.',
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.folder_open),
              label: const Text('Elegir archivo'),
            ),
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    List<IncomingItem> of(IncomingKind k) => [
      for (final i in _items)
        if (i.kind == k) i,
    ];
    final same = of(IncomingKind.same).length;
    final changes = _items.length - same;
    final groups = [
      ('Nuevos', of(IncomingKind.added)),
      ('Con otro precio', of(IncomingKind.price)),
      ('Con otros cambios', of(IncomingKind.other)),
      ('Están en su papelera', of(IncomingKind.trashed)),
    ];
    return PopScope(
      canPop: !_busy,
      child: BusyGuard(
        busy: _busy,
        message: 'Guardando…',
        child: Scaffold(
          appBar: AppBar(title: const Text('Recibir productos')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Enviado por ${file.author} el '
                  '${DateFormat("d 'de' MMMM, HH:mm", 'es').format(file.createdAt)}'
                  '${same == 0 ? '' : '\n$same ${same == 1 ? 'producto ya está igual' : 'productos ya están iguales'}'}',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              if (changes == 0)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: EmptyState(
                    icon: Icons.check_circle_outline,
                    message: 'Ya tiene todo al día.\nNo hay nada que guardar.',
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Marcado: se guarda. Sin marcar: se queda como está.',
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          ActionChip(
                            label: const Text('Marcar todo'),
                            onPressed: () => _mark(
                              _items.where((i) => i.kind != IncomingKind.same),
                            ),
                          ),
                          ActionChip(
                            label: const Text('Solo los nuevos'),
                            onPressed: () => _mark(of(IncomingKind.added)),
                          ),
                          ActionChip(
                            label: const Text('Dejar todo como está'),
                            onPressed: () => _mark(const []),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              for (final (title, list) in groups)
                if (list.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                    child: Text(
                      '$title (${list.length})',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  for (final i in list)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: _IncomingTile(
                        i,
                        selected: _selected.contains(i),
                        onChanged: (v) => setState(
                          () => v ? _selected.add(i) : _selected.remove(i),
                        ),
                      ),
                    ),
                ],
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: changes == 0
                  ? FilledButton(
                      onPressed: () => context.go('/'),
                      child: const Text('Ir al inicio'),
                    )
                  : FilledButton.icon(
                      onPressed: _selected.isEmpty ? null : _save,
                      icon: const Icon(Icons.check),
                      label: Text(
                        _selected.isEmpty
                            ? 'Marque lo que quiere guardar'
                            : 'Guardar ${_selected.length} de $changes',
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IncomingTile extends StatelessWidget {
  const _IncomingTile(
    this.item, {
    required this.selected,
    required this.onChanged,
  });
  final IncomingItem item;
  final bool selected;
  final ValueChanged<bool> onChanged;

  /// Qué pasará con este producto según esté marcado o no.
  String get _outcome {
    // Espacio que no se corta: "Bs" y el monto van siempre juntos.
    String bs(int cents) => formatBs(cents).replaceAll(' ', '\u00A0');
    final now = item.local == null ? '' : bs(item.local!.priceCents);
    final rest = item.changes.join(', ');
    return switch (item.kind) {
      IncomingKind.added => selected ? 'Se agregará' : 'No se agregará',
      IncomingKind.trashed =>
        selected ? 'Se recuperará de la papelera' : 'Seguirá en la papelera',
      IncomingKind.price =>
        selected
            ? 'Cambia de $now a ${bs(item.incoming.priceCents)}'
                  '${rest.isEmpty ? '' : '\nTambién cambia: $rest'}'
            : 'Se queda en $now',
      _ => selected ? 'Cambia: $rest' : 'Se queda como está',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final x = item.incoming;
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      child: InkWell(
        onTap: () => onChanged(!selected),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
          child: Row(
            children: [
              Checkbox(value: selected, onChanged: (v) => onChanged(v!)),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      x.fullName,
                      style: theme.textTheme.titleMedium?.copyWith(height: 1.2),
                    ),
                    if (x.brand != null) Text(x.brand!, style: muted),
                    Text(
                      item.newSection
                          ? '${item.sectionName} (sección nueva)'
                          : item.sectionName,
                      style: muted,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _outcome,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (item.localIsNewer)
                      Text(
                        'El de este celular es más reciente',
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: PriceTag(
                      x.priceCents,
                      unit: x.saleUnit == SaleUnit.kg ? '/kg' : null,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
