import 'package:intl/intl.dart';

final _bs = NumberFormat('#,##0.00', 'es');

/// 850 → "Bs 8,50"
String formatBs(int cents) => 'Bs ${_bs.format(cents / 100)}';

/// "8,50" / "8.50" / "8" → 850. Devuelve null si no es un número válido.
int? parseBsToCents(String input) {
  final cleaned = input.trim().replaceAll('Bs', '').replaceAll(' ', '');
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned.replaceAll(',', '.'));
  if (value == null || value < 0) return null;
  return (value * 100).round();
}

/// 850 → "8,50" (para rellenar campos de texto).
String centsToInput(int cents) =>
    (cents / 100).toStringAsFixed(2).replaceAll('.', ',');

/// Cantidades: 30.0 → "30", 0.5 → "0,5"
String formatQty(double qty) {
  if (qty == qty.roundToDouble()) return qty.toInt().toString();
  return qty.toString().replaceAll('.', ',');
}

double? parseQty(String input) {
  final v = double.tryParse(input.trim().replaceAll(',', '.'));
  if (v == null || v < 0) return null;
  return v;
}
