import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/providers.dart';
import '../core/money.dart';
import 'widgets/cart_actions.dart';
import 'widgets/product_widgets.dart';

const _formats = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.code39,
  BarcodeFormat.itf2of5,
];

/// Escáner de códigos de barras con la cámara (funciona sin internet).
///
/// - Modo consulta (por defecto): si el producto existe abre su ficha;
///   si no existe, ofrece registrarlo.
/// - Modo `forSale`: cada código se agrega a la venta y sigue escaneando.
/// - Modo `pickOnly`: solo devuelve el código leído (para el formulario).
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key, this.pickOnly = false, this.forSale = false});
  final bool pickOnly;
  final bool forSale;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  late final _controller = MobileScannerController(
    // Al vender se puede pasar varias veces el mismo código.
    detectionSpeed: widget.forSale
        ? DetectionSpeed.normal
        : DetectionSpeed.noDuplicates,
    formats: _formats,
  );
  bool _handling = false;

  /// Último código visto al vender y cuándo. Mientras el mismo producto siga
  /// frente a la cámara no se vuelve a sumar.
  String? _lastCode;
  DateTime _lastSeen = DateTime(0);
  ({String text, bool error})? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final code = _firstCode(capture);
    if (code == null) return;
    if (widget.forSale) {
      final now = DateTime.now();
      final same =
          code == _lastCode &&
          now.difference(_lastSeen) < const Duration(milliseconds: 1200);
      _lastCode = code;
      _lastSeen = now;
      if (same) return;
    }
    await _handleCode(code);
  }

  Future<void> _addToSale(String code) async {
    final found = await ref.read(dbProvider).findByAnyBarcode(code);
    final line = found == null
        ? null
        : await ref
              .read(cartProvider.notifier)
              .add(found.product.id, packageId: found.package?.id);
    if (!mounted) return;
    if (line == null) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    setState(() {
      _handling = false;
      _message = line == null
          ? (text: 'No está registrado: $code', error: true)
          : (
              text:
                  '${lineName(line)}\n${formatQty(line.qty)}${line.isKg ? ' kg' : ''} · ${formatBs(line.totalCents)}',
              error: false,
            );
    });
  }

  String? _firstCode(BarcodeCapture? capture) => capture?.barcodes
      .map((b) => b.rawValue)
      .whereType<String>()
      .where((c) => c.isNotEmpty)
      .firstOrNull;

  /// Lee el código de barras desde una foto guardada en la galería.
  Future<void> _fromGallery() async {
    // Mientras se elige la foto, ignorar lo que vea la cámara.
    _handling = true;
    String? code;
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) {
        _handling = false;
        return;
      }
      code = _firstCode(
        await _controller.analyzeImage(picked.path, formats: _formats),
      );
    } catch (_) {
      // Foto dañada o ilegible: se trata igual que "sin código".
    }
    if (!mounted) return;
    if (code == null) {
      _handling = false;
      showSnack(
        context,
        'No se encontró un código en esa foto. Pruebe con una más cercana y nítida.',
        error: true,
      );
      return;
    }
    await _handleCode(code);
  }

  Future<void> _handleCode(String code) async {
    _handling = true;
    if (widget.pickOnly) {
      if (mounted) context.pop(code);
      return;
    }
    if (widget.forSale) return _addToSale(code);
    final found = await ref.read(dbProvider).findByAnyBarcode(code);
    if (!mounted) return;
    if (found != null) {
      final package = found.package;
      context.pushReplacement(
        '/product/${found.product.id}'
        '${package == null ? '' : '?package=${package.id}'}',
      );
      return;
    }
    await _controller.stop();
    if (!mounted) return;
    final register = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.help_outline, size: 48),
            const SizedBox(height: 8),
            Text(
              'Producto no registrado',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text('Código: $code'),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(c, true),
                icon: const Icon(Icons.add),
                label: const Text('Registrar producto nuevo'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Escanear otro'),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (register == true) {
      context.pushReplacement(
        '/product/new?barcode=${Uri.encodeComponent(code)}',
      );
    } else {
      _handling = false;
      await _controller.start();
    }
  }

  Future<void> _typeCode() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Escribir código'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'Ej. 7771234567890'),
          onSubmitted: (v) => Navigator.pop(c, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (code != null && code.isNotEmpty) await _handleCode(code);
  }

  Widget _saleBar() {
    final total = cartTotal(ref.watch(cartProvider));
    final scheme = Theme.of(context).colorScheme;
    final message = _message;
    return Material(
      color: scheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                message?.text ?? 'Pase los productos uno por uno',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: message?.error == true ? scheme.error : null,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => context.pop(),
                child: Text('Listo · ${formatBs(total)}'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScanner() => MobileScanner(
    controller: _controller,
    onDetect: _onDetect,
    fit: BoxFit.cover,
    placeholderBuilder: (_) => const ColoredBox(color: Colors.black),
    errorBuilder: (context, error) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error.errorCode == MobileScannerErrorCode.permissionDenied
              ? 'Sin permiso para usar la cámara.\n'
                    'Actívelo en Ajustes → Aplicaciones.'
              : 'No se pudo abrir la cámara.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          widget.forSale
              ? 'Vender'
              : widget.pickOnly
              ? 'Escanear código'
              : 'Consultar precio',
        ),
        actions: [
          IconButton(
            tooltip: 'Leer desde una foto',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: _fromGallery,
          ),
          IconButton(
            tooltip: 'Linterna',
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
          IconButton(
            tooltip: 'Escribir código',
            icon: const Icon(Icons.keyboard),
            onPressed: _typeCode,
          ),
        ],
      ),
      bottomNavigationBar: widget.forSale ? _saleBar() : null,
      // StackFit.expand: el área ocupa TODA la pantalla. Sin esto se
      // encogía al tamaño del marco blanco y quedaba en la esquina.
      body: Stack(
        fit: StackFit.expand,
        children: [
          // La cámara ocupa toda la pantalla y se muestra recién cuando
          // Android informa su tamaño. Antes de eso se dibujaba un instante
          // pequeña en la esquina superior izquierda.
          Positioned.fill(
            child: ValueListenableBuilder<MobileScannerState>(
              valueListenable: _controller,
              builder: (context, state, child) {
                final ready =
                    state.error != null ||
                    (state.isRunning && state.size != Size.zero);
                return AnimatedOpacity(
                  opacity: ready ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: child,
                );
              },
              child: _buildScanner(),
            ),
          ),
          // Marco guía
          IgnorePointer(
            child: Center(
              child: Container(
                width: 280,
                height: 160,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Text(
              textAlign: TextAlign.center,
              'Apunte al código de barras',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
        ],
      ),
    );
  }
}
