import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/background_remover.dart';
import '../data/photo_storage.dart';

enum _Choice { original, noBackground }

/// Vista previa después de tomar o elegir una foto: el usuario compara
/// **Original** y **Sin fondo** y elige cuál guardar.
///
/// Devuelve la ruta relativa de la foto elegida, o `null` si cancela.
/// La foto que no se usa se borra del celular.
class PhotoPreviewScreen extends StatefulWidget {
  const PhotoPreviewScreen({super.key, required this.originalPath});
  final String originalPath;

  static Future<String?> open(BuildContext context, String originalPath) =>
      Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PhotoPreviewScreen(originalPath: originalPath),
        ),
      );

  @override
  State<PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<PhotoPreviewScreen> {
  _Choice _choice = _Choice.noBackground;
  String? _processedPath;
  String? _error;
  bool _processing = true;
  bool _decided = false;

  @override
  void initState() {
    super.initState();
    _process();
  }

  Future<void> _process() async {
    setState(() {
      _processing = true;
      _error = null;
    });
    try {
      final path = await BackgroundRemover.process(widget.originalPath);
      if (!mounted) {
        _deleteQuietly(path);
        return;
      }
      setState(() => _processedPath = path);
    } on BackgroundRemovalException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _choice = _Choice.original;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'No se pudo quitar el fondo.';
          _choice = _Choice.original;
        });
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _deleteQuietly(String? rel) {
    if (rel == null) return;
    try {
      final f = PhotoStorage.instance.resolve(rel);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  void _use() {
    _decided = true;
    final useProcessed =
        _choice == _Choice.noBackground && _processedPath != null;
    _deleteQuietly(useProcessed ? widget.originalPath : _processedPath);
    Navigator.pop(context, useProcessed ? _processedPath : widget.originalPath);
  }

  @override
  void dispose() {
    // Cancelado (botón atrás o ✕): no dejar fotos sueltas en el celular.
    if (!_decided) {
      _deleteQuietly(widget.originalPath);
      _deleteQuietly(_processedPath);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showingProcessed = _choice == _Choice.noBackground;
    final String? shownPath = showingProcessed
        ? _processedPath
        : widget.originalPath;
    final canUse = !(showingProcessed && _processedPath == null);

    return Scaffold(
      appBar: AppBar(title: const Text('Foto del producto')),
      body: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: shownPath != null
                  ? Image.file(
                      File(PhotoStorage.instance.resolve(shownPath).path),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(
                            'Quitando fondo…',
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: theme.colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  TextButton(
                    onPressed: _process,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Choice>(
                segments: [
                  const ButtonSegment(
                    value: _Choice.original,
                    icon: Icon(Icons.image_outlined),
                    label: Text('Original'),
                  ),
                  ButtonSegment(
                    value: _Choice.noBackground,
                    enabled: _error == null,
                    icon: _processing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.content_cut),
                    label: const Text('Sin fondo'),
                  ),
                ],
                selected: {_choice},
                onSelectionChanged: (s) => setState(() => _choice = s.first),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: canUse ? _use : null,
                      icon: const Icon(Icons.check),
                      label: const Text('Usar esta foto'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
