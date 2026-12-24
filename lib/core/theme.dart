import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;

/// Amarillo de etiqueta de estante: se usa SOLO para precios y para el botón
/// que los consulta. Así el ojo encuentra el precio al instante.
const kPriceYellow = Color(0xFFFFCE3A);
const kOnPriceYellow = Color(0xFF2A2000);

const _green = Color(0xFF0B5A41);
const _ink = Color(0xFF15211B);
const _line = Color(0xFFDDE4DE);

/// Tema de la app: verde de la tienda sobre fondo claro, tarjetas blancas,
/// botones y textos grandes para usar rápido en el mostrador.
ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: _green).copyWith(
    primary: _green,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFD5EBDF),
    onPrimaryContainer: const Color(0xFF07382A),
    secondaryContainer: const Color(0xFFE1EDE5),
    onSecondaryContainer: const Color(0xFF14382A),
    surface: const Color(0xFFF3F6F2),
    onSurface: _ink,
    onSurfaceVariant: const Color(0xFF56645C),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainerHighest: const Color(0xFFE6ECE7),
    outline: const Color(0xFF8A978F),
    outlineVariant: _line,
    surfaceTint: Colors.transparent,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final buttonText = base.textTheme.labelLarge!.copyWith(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );
  return base.copyWith(
    visualDensity: VisualDensity.comfortable,
    scaffoldBackgroundColor: scheme.surface,
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: _ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: _ink,
        fontSize: 21,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: _line, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: border(_line),
      enabledBorder: border(_line),
      focusedBorder: border(_green, 2),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 54),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        side: const BorderSide(color: _line, width: 1.5),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        textStyle: buttonText.copyWith(fontSize: 15),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: _green,
      foregroundColor: Colors.white,
      elevation: 2,
      extendedTextStyle: buttonText,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    popupMenuTheme: PopupMenuThemeData(color: Colors.white, shape: shape),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
    // Transición de pantallas: deslizar de lado, sin desvanecer a un color
    // de fondo (el desvanecido por defecto de Android se ve como parpadeo).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: CupertinoPageTransitionsBuilder()},
    ),
  );
}

/// Nombre de la app. El que se ve bajo el ícono está en AndroidManifest.xml.
const kAppName = 'Mi Tienda';

/// Se muestra hasta que la tienda ponga su propio nombre.
const kDefaultStoreName = 'Mi Tienda';
