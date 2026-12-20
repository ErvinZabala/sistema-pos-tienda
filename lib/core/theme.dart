import 'package:material_ui/material_ui.dart';

/// Tema de la app: botones y textos grandes, pensados para usar
/// rápido en el mostrador.
ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32));
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    visualDensity: VisualDensity.comfortable,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      centerTitle: false,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    ),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
  );
}

/// Nombre de la tienda (provisional; se podrá cambiar desde la app).
const kStoreName = 'Mi Tienda';
