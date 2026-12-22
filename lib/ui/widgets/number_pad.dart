import 'package:material_ui/material_ui.dart';

/// Teclado numérico propio de la app: aparece al instante y no mueve la
/// pantalla, a diferencia del teclado del celular.
class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.text,
    required this.onChanged,
    this.decimals = 2,
  });
  final String text;
  final ValueChanged<String> onChanged;

  /// Cuántos decimales se pueden escribir (0 = solo enteros).
  final int decimals;

  void _press(String k) {
    if (k == '⌫') {
      if (text.isNotEmpty) onChanged(text.substring(0, text.length - 1));
      return;
    }
    final comma = text.indexOf(',');
    if (k == ',') {
      if (comma < 0) onChanged(text.isEmpty ? '0,' : '$text,');
      return;
    }
    if (comma >= 0 && text.length - comma > decimals) return;
    if (comma < 0 && text.length >= 6) return;
    onChanged(text == '0' ? k : text + k);
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [decimals > 0 ? ',' : '', '0', '⌫'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Row(
            children: [
              for (final k in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: k.isEmpty
                        ? const SizedBox(height: 54)
                        : SizedBox(
                            height: 54,
                            child: FilledButton.tonal(
                              onPressed: () => _press(k),
                              child: k == '⌫'
                                  ? const Icon(
                                      Icons.backspace_outlined,
                                      semanticLabel: 'Borrar',
                                    )
                                  : Text(
                                      k,
                                      style: const TextStyle(fontSize: 24),
                                    ),
                            ),
                          ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
