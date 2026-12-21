import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../core/money.dart';
import '../data/photo_storage.dart';
import '../data/product_recognizer.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

enum _Step { camera, preparing, analyzing, results, error }

/// Identificar un producto sacándole una foto: muestra
/// "¿Es este, este o este?" y la persona elige.
class IdentifyScreen extends ConsumerStatefulWidget {
  const IdentifyScreen({super.key});

  @override
  ConsumerState<IdentifyScreen> createState() => _IdentifyScreenState();
}

class _IdentifyScreenState extends ConsumerState<IdentifyScreen> {
  _Step _step = _Step.camera;
  String? _photoRel; // foto temporal de la consulta
  Fingerprint? _query;
  List<Candidate> _candidates = [];
  int _prepDone = 0, _prepTotal = 0;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _takePhoto());
  }

  @override
  void dispose() {
    _deleteTemp();
    super.dispose();
  }

  void _deleteTemp() {
    final rel = _photoRel;
    _photoRel = null;
    if (rel == null) return;
    try {
      final f = PhotoStorage.instance.resolve(rel);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _takePhoto({ImageSource source = ImageSource.camera}) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (!mounted) return;
    if (picked == null) {
      // Canceló la cámara sin haber sacado ninguna foto: volver.
      if (_photoRel == null) context.pop();
      return;
    }
    _deleteTemp();
    final rel = await PhotoStorage.instance.importPhoto(picked.path);
    if (!mounted) return;
    setState(() {
      _photoRel = rel;
      _candidates = [];
    });
    await _analyze();
  }

  Future<void> _analyze() async {
    final db = ref.read(dbProvider);
    try {
      // 1) Asegurar huellas de las fotos guardadas (solo la primera vez
      //    o cuando hay fotos nuevas).
      setState(() => _step = _Step.preparing);
      await ProductRecognizer.ensureFingerprints(
        db,
        onProgress: (d, t) {
          if (mounted) {
            setState(() {
              _prepDone = d;
              _prepTotal = t;
            });
          }
        },
      );

      // 2) Analizar la foto tomada y comparar.
      if (!mounted) return;
      setState(() => _step = _Step.analyzing);
      final file = PhotoStorage.instance.resolve(_photoRel!);
      final query = await ProductRecognizer.fingerprintOf(file.path);
      final candidates = await ProductRecognizer.rank(db, query);
      if (!mounted) return;
      setState(() {
        _query = query;
        _candidates = candidates;
        _step = _Step.results;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'No se pudo analizar la foto: $e';
          _step = _Step.error;
        });
      }
    }
  }

  Future<void> _choose(Candidate c) async {
    final q = _query;
    if (q != null) {
      // La app "aprende": esta foto ahora también reconoce a este producto.
      await ProductRecognizer.learn(ref.read(dbProvider), c.item.product.id, q);
    }
    if (mounted) context.pushReplacement('/product/${c.item.product.id}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Identificar por foto')),
      body: switch (_step) {
        _Step.camera => const DelayedLoading(),
        _Step.preparing => _Progress(
          title: 'Preparando fotos de productos…',
          subtitle: _prepTotal == 0
              ? null
              : '$_prepDone de $_prepTotal\n(solo la primera vez o con fotos nuevas)',
          value: _prepTotal == 0 ? null : _prepDone / _prepTotal,
        ),
        _Step.analyzing => const _Progress(title: 'Buscando el producto…'),
        _Step.error => EmptyState(icon: Icons.error_outline, message: _error),
        _Step.results => _results(context),
      },
      bottomNavigationBar: _step == _Step.results || _step == _Step.error
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: () => context.pushReplacement('/search'),
                        icon: const Icon(Icons.search),
                        label: const Text('Buscar a mano'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _takePhoto(),
                        icon: const Icon(Icons.photo_camera),
                        label: const Text('Otra foto'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _results(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (_photoRel != null)
          Container(
            height: 160,
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.file(
              File(PhotoStorage.instance.resolve(_photoRel!).path),
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _candidates.isEmpty
                ? 'No encontré un producto parecido'
                : '¿Cuál es el producto?',
            style: theme.textTheme.titleLarge,
          ),
        ),
        if (_candidates.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Pruebe con otra foto (de frente, con la etiqueta visible y buena luz) '
              'o búsquelo a mano. Si es un producto nuevo, regístrelo con foto: '
              'así la próxima vez lo reconoce.',
            ),
          ),
        for (var i = 0; i < _candidates.length; i++)
          _CandidateTile(
            candidate: _candidates[i],
            best: i == 0,
            onTap: () => _choose(_candidates[i]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextButton.icon(
            onPressed: () => context.pushReplacement('/product/new'),
            icon: const Icon(Icons.add),
            label: const Text('Ninguno: registrar producto nuevo'),
          ),
        ),
      ],
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.best,
    required this.onTap,
  });
  final Candidate candidate;
  final bool best;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = candidate.item.product;
    final subtitle = [
      if (p.brand != null) p.brand!,
      if (p.presentation != null) p.presentation!,
      candidate.item.sectionName,
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: best ? theme.colorScheme.primaryContainer : null,
      child: ListTile(
        contentPadding: const EdgeInsets.all(10),
        leading: PhotoThumb(candidate.item.photoPath, size: 64),
        title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatBs(p.priceCents),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${best ? '⭐ ' : ''}${candidate.percent} %',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.title, this.subtitle, this.value});
  final String title;
  final String? subtitle;
  final double? value;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 220,
              child: value == null
                  ? const LinearProgressIndicator()
                  : LinearProgressIndicator(value: value),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}
