/// Normaliza texto para búsqueda: minúsculas, sin tildes, espacios simples.
/// "Jabón  BOLÍVAR" → "jabon bolivar"
String normalize(String input) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const to = 'aaaaaeeeeiiiiooooouuuunc';
  final lower = input.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final i = from.indexOf(ch);
    buffer.write(i >= 0 ? to[i] : ch);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Texto de búsqueda de un producto: nombre + marca + presentación + código.
String buildSearchText({
  required String name,
  String? brand,
  String? presentation,
  String? barcode,
}) =>
    normalize([name, brand, presentation, barcode]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(' '));
