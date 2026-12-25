import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/product_recognizer.dart';
import '../data/providers.dart';
import '../data/worker_mode.dart';
import 'widgets/cart_actions.dart';
import 'missing_screen.dart';
import 'widgets/product_widgets.dart';

enum _Step { camera, preparing, analyzing, results, error }

/// ¿Cuánto cuesta? Se saca una foto y aparecen los productos más parecidos
/// con TODOS sus tamaños y precios. La persona mira el tamaño en el envase.
class IdentifyScreen extends ConsumerStatefulWidget {
  const IdentifyScreen({super.key, this.forSale = false});

  /// Al vender: tocar un tamaño lo agrega a la venta.
  final bool forSale;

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

  Future<void> _choose(Product p, {required bool learn}) async {
    final q = _query;
    if (learn && q != null) {
      // La app "aprende": esta foto ahora también reconoce a este producto.
      _query = null; // una sola vez por foto
      await ProductRecognizer.learn(ref.read(dbProvider), p.id, q);
    }
    if (!mounted) return;
    if (widget.forSale) {
      final added = await addToCart(context, ref, p.id);
      if (added && mounted) context.pop();
    } else {
      context.push('/product/${p.id}');
    }
  }

  /// Registrar lo que no se encontró, aprovechando la foto ya sacada.
  void _register() {
    final photo = _photoRel;
    _photoRel = null; // ahora es del formulario: no borrarla
    context.pushReplacement(
      photo == null
          ? '/product/new'
          : '/product/new?photo=${Uri.encodeQueryComponent(photo)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('¿Cuánto cuesta?')),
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
                        onPressed: () => context.pushReplacement(
                          widget.forSale ? '/search?mode=sale' : '/search',
                        ),
                        icon: const Icon(Icons.search),
                        label: const Text('Buscar'),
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
            height: 120,
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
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
                ? 'No encontré este producto'
                : _candidates.first.sure
                ? 'Mire el tamaño en el envase'
                : 'No estoy seguro',
            style: theme.textTheme.titleLarge,
          ),
        ),
        if (_candidates.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Puede que no esté registrado. Si cree que sí, saque otra foto de '
              'frente, con el nombre visible y buena luz, o búsquelo por su '
              'nombre.',
            ),
          )
        else if (!_candidates.first.sure)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'No reconocí el nombre en el envase. Esto se parece a simple '
              'vista: revise que sea el mismo.',
            ),
          ),
        for (var i = 0; i < _candidates.length; i++)
          FamilyCard(
            items: _candidates[i].items,
            best: i == 0 && _candidates[i].sure,
            // Solo se aprende de lo que se reconoció por su nombre: tocar una
            // sugerencia a simple vista puede ser pura curiosidad.
            onTap: (p) => _choose(p, learn: _candidates[i].sure),
          ),
        if (ref.watch(canEditProvider))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextButton.icon(
              onPressed: _register,
              icon: const Icon(Icons.add),
              label: const Text('No está: registrarlo con esta foto'),
            ),
          )
        else if (_candidates.isEmpty || !_candidates.first.sure)
          ReportMissing(key: ValueKey(_photoRel), photo: _photoRel),
      ],
    );
  }
}

/// Un producto con todos sus tamaños y precios a la vista.
class FamilyCard extends StatelessWidget {
  const FamilyCard({
    super.key,
    required this.items,
    required this.best,
    required this.onTap,
  });
  final List<ProductListItem> items;

  /// El más parecido a la foto.
  final bool best;
  final ValueChanged<Product> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = items.first.product;
    final photo = items.map((i) => i.photoPath).nonNulls.firstOrNull;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: best
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                PhotoThumb(photo, size: 68, section: items.first.section),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (best)
                        Text(
                          'Lo más parecido',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge,
                      ),
                      if (p.brand != null) Text(p.brand!),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final it in items)
            SizePriceRow(product: it.product, onTap: () => onTap(it.product)),
        ],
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
