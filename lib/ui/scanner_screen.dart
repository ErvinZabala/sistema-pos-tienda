import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/providers.dart';

/// Escáner de códigos de barras con la cámara (funciona sin internet).
///
/// - Modo consulta (por defecto): si el producto existe abre su ficha;
///   si no existe, ofrece registrarlo.
/// - Modo `pickOnly`: solo devuelve el código leído (para el formulario).
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key, this.pickOnly = false});
  final bool pickOnly;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.itf2of5,
    ],
  );
  bool _handling = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final code = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .firstOrNull;
    if (code == null || code.isEmpty) return;
    await _handleCode(code);
  }

  Future<void> _handleCode(String code) async {
    _handling = true;
    if (widget.pickOnly) {
      if (mounted) context.pop(code);
      return;
    }
    final product = await ref.read(dbProvider).findByBarcode(code);
    if (!mounted) return;
    if (product != null) {
      context.pushReplacement('/product/${product.id}');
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
        title: Text(widget.pickOnly ? 'Escanear código' : 'Consultar precio'),
        actions: [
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
