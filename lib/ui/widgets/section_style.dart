import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Íconos para las secciones. En la base de datos se guarda la clave.
const sectionIcons = <String, (IconData, String)>{
  'basket': (LucideIcons.shoppingBasket, 'Canasta'),
  'grain': (LucideIcons.wheat, 'Granos'),
  'milk': (LucideIcons.milk, 'Leche'),
  'egg': (LucideIcons.egg, 'Huevos'),
  'soda': (LucideIcons.cupSoda, 'Refrescos'),
  'water': (LucideIcons.glassWater, 'Agua y jugos'),
  'beer': (LucideIcons.beer, 'Cerveza'),
  'wine': (LucideIcons.wine, 'Vinos y licores'),
  'coffee': (LucideIcons.coffee, 'Café y té'),
  'bread': (LucideIcons.croissant, 'Panadería'),
  'cake': (LucideIcons.cakeSlice, 'Tortas'),
  'cookie': (LucideIcons.cookie, 'Galletas'),
  'candy': (LucideIcons.candy, 'Dulces'),
  'icecream': (LucideIcons.iceCreamCone, 'Helados'),
  'meat': (LucideIcons.ham, 'Embutidos'),
  'chicken': (LucideIcons.drumstick, 'Pollo'),
  'fish': (LucideIcons.fish, 'Pescado y atún'),
  'frozen': (LucideIcons.snowflake, 'Congelados'),
  'soup': (LucideIcons.soup, 'Fideos y sopas'),
  'spices': (LucideIcons.leaf, 'Condimentos'),
  'fruit': (LucideIcons.apple, 'Frutas'),
  'vegetable': (LucideIcons.carrot, 'Verduras'),
  'nuts': (LucideIcons.nut, 'Frutos secos'),
  'snack': (LucideIcons.sandwich, 'Comida rápida'),
  'cleaning': (LucideIcons.sprayCan, 'Limpieza'),
  'broom': (LucideIcons.brushCleaning, 'Escobas'),
  'soap': (LucideIcons.soapDispenserDroplet, 'Jabón e higiene'),
  'beauty': (LucideIcons.sparkles, 'Belleza'),
  'baby': (LucideIcons.baby, 'Bebé'),
  'pet': (LucideIcons.pawPrint, 'Mascotas'),
  'medicine': (LucideIcons.pill, 'Medicinas'),
  'home': (LucideIcons.house, 'Hogar'),
  'kitchen': (LucideIcons.utensils, 'Cocina'),
  'light': (LucideIcons.lightbulb, 'Focos'),
  'battery': (LucideIcons.batteryMedium, 'Pilas'),
  'fire': (LucideIcons.flame, 'Velas y fósforos'),
  'tools': (LucideIcons.wrench, 'Herramientas'),
  'school': (LucideIcons.pencil, 'Librería'),
  'clothes': (LucideIcons.shirt, 'Ropa'),
  'toy': (LucideIcons.toyBrick, 'Juguetes'),
  'gift': (LucideIcons.gift, 'Regalos'),
  'box': (LucideIcons.package, 'Varios'),
};

/// Las secciones creadas antes guardaban un emoji.
const _fromEmoji = {
  '🍚': 'grain',
  '🥛': 'milk',
  '🥤': 'soda',
  '🧴': 'cleaning',
  '🧼': 'soap',
  '🍬': 'candy',
  '🍞': 'bread',
  '🌭': 'meat',
  '🧂': 'spices',
  '🏠': 'home',
  '🥚': 'egg',
  '🍪': 'cookie',
  '🧃': 'water',
  '🍺': 'beer',
  '🧻': 'soap',
  '🪥': 'soap',
  '🍝': 'soup',
  '🥫': 'basket',
  '🫒': 'spices',
  '☕': 'coffee',
  '🍫': 'candy',
  '🧀': 'milk',
  '🍗': 'chicken',
  '🐶': 'pet',
  '👶': 'baby',
  '💊': 'medicine',
  '🔋': 'battery',
  '🕯️': 'fire',
  '🧹': 'broom',
};

/// Clave del ícono a partir de lo guardado (clave nueva o emoji antiguo).
String sectionIconKey(String stored) =>
    sectionIcons.containsKey(stored) ? stored : _fromEmoji[stored] ?? 'box';

IconData sectionIcon(String stored) => sectionIcons[sectionIconKey(stored)]!.$1;

/// Fondo suave y tinta fuerte del mismo tono. Se fija la luz de cada uno para
/// que todas las secciones combinen y se lean, sea cual sea el color elegido.
({Color soft, Color strong, Color ink}) sectionTones(int color) {
  final hsl = HSLColor.fromColor(Color(color));
  final gray = hsl.saturation < 0.25;
  Color tone(double s, double l) =>
      hsl.withSaturation(gray ? s * 0.25 : s).withLightness(l).toColor();
  return (
    soft: tone(0.62, 0.90),
    strong: tone(0.62, 0.42),
    ink: tone(0.6, 0.2),
  );
}

/// Ícono de la sección sobre un cuadro de su color.
class SectionBadge extends StatelessWidget {
  const SectionBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
  });
  final String icon;
  final int color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tones = sectionTones(color);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tones.soft,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(sectionIcon(icon), size: size * 0.55, color: tones.strong),
    );
  }
}
