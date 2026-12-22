import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/inventory.dart';

String formatDay(DateTime d) => DateFormat('d MMM yyyy', 'es').format(d);

/// "Vence en 5 días", "Vence hoy", "Venció hace 2 días".
String expiryText(DateTime d) {
  final n = daysUntil(d);
  if (n == 0) return 'Vence hoy';
  if (n == 1) return 'Vence mañana';
  if (n == -1) return 'Venció ayer';
  return n > 0 ? 'Vence en $n días' : 'Venció hace ${-n} días';
}

/// Rojo: vencido o 7 días. Naranja: 15 días. Ámbar oscuro: 30 días.
Color? expiryColor(DateTime? d) {
  if (d == null) return null;
  final n = daysUntil(d);
  if (n <= 7) return const Color(0xFFC62828);
  if (n <= 15) return const Color(0xFFD84315);
  if (n <= 30) return const Color(0xFF8D6200);
  return null;
}

Future<DateTime?> pickExpiry(BuildContext context, DateTime? current) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: current ?? now,
    firstDate: DateTime(now.year - 2),
    lastDate: DateTime(now.year + 15),
    helpText: 'Fecha de vencimiento',
  );
}

/// Campo de fecha de vencimiento: se toca y abre el calendario (sin teclado).
class ExpiryField extends StatelessWidget {
  const ExpiryField({super.key, required this.value, required this.onChanged});
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      // Que no reaparezca el teclado al cerrar el calendario.
      FocusManager.instance.primaryFocus?.unfocus();
      final d = await pickExpiry(context, value);
      if (d != null) onChanged(d);
    },
    child: InputDecorator(
      isEmpty: value == null,
      decoration: InputDecoration(
        labelText: 'Vence el',
        hintText: 'Opcional',
        helperText: value == null ? null : expiryText(value!),
        prefixIcon: const Icon(Icons.event_outlined),
        suffixIcon: value == null
            ? null
            : IconButton(
                tooltip: 'Quitar fecha',
                icon: const Icon(Icons.clear),
                onPressed: () => onChanged(null),
              ),
      ),
      child: value == null ? null : Text(formatDay(value!)),
    ),
  );
}
