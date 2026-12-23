import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/db/database.dart';
import '../../data/providers.dart';
import 'number_pad.dart';
import 'product_widgets.dart';

String lineName(SaleLine l) => l.package == null
    ? l.product.fullName
    : '${l.product.fullName} · ${l.package!.name}';

/// Agrega un producto a la venta. Si se vende también por caja o paquete,
/// pregunta cuál; si se vende por kilo, pide el peso.
/// Devuelve false si se canceló.
Future<bool> addToCart(
  BuildContext context,
  WidgetRef ref,
  String productId,
) async {
  final d = await ref.read(dbProvider).watchProductDetail(productId).first;
  if (d == null || !context.mounted) return false;
  String? packageId;
  final isKg = d.product.saleUnit == SaleUnit.kg;
  if (d.packages.isNotEmpty) {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                d.product.fullName,
                style: Theme.of(c).textTheme.titleLarge,
              ),
            ),
            ListTile(
              title: Text(isKg ? 'Por kilo' : 'Suelto'),
              trailing: _Price(d.product.priceCents),
              onTap: () => Navigator.pop(c, ''),
            ),
            for (final p in d.packages)
              ListTile(
                title: Text('${p.name} (${formatQty(p.units)})'),
                trailing: _Price(p.priceCents),
                onTap: () => Navigator.pop(c, p.id),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return false;
    if (choice.isNotEmpty) packageId = choice;
  }
  final cart = ref.read(cartProvider.notifier);
  final line = await cart.add(productId, packageId: packageId);
  if (line == null) return false;
  if (line.isKg && context.mounted) {
    final q = await askQty(context, line);
    // Recién agregado y cancelado: no dejar 1 kg que nadie pidió.
    cart.setQty(line, q ?? line.qty - 1);
    return q != null && q > 0;
  }
  return true;
}

class _Price extends StatelessWidget {
  const _Price(this.cents);
  final int cents;

  @override
  Widget build(BuildContext context) => Text(
    formatBs(cents),
    style: Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.bold),
  );
}

/// Pide la cantidad con el teclado de la app. null = canceló.
Future<double?> askQty(BuildContext context, SaleLine line) =>
    showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _QtySheet(line),
    );

class _QtySheet extends StatefulWidget {
  const _QtySheet(this.line);
  final SaleLine line;

  @override
  State<_QtySheet> createState() => _QtySheetState();
}

class _QtySheetState extends State<_QtySheet> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final q = parseQty(_text);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(lineName(l), style: theme.textTheme.titleMedium),
            Text(
              '${_text.isEmpty ? formatQty(l.qty) : _text}${l.isKg ? ' kg' : ''}',
              style: theme.textTheme.displaySmall?.copyWith(
                color: _text.isEmpty ? theme.colorScheme.outline : null,
              ),
            ),
            Text(formatBs(l.withQty(q ?? l.qty).totalCents)),
            const SizedBox(height: 8),
            NumberPad(
              text: _text,
              decimals: l.isKg ? 3 : 0,
              onChanged: (t) => setState(() => _text = t),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (_text.isNotEmpty && (q == null || q <= 0)) {
                    showSnack(context, 'Escriba una cantidad', error: true);
                    return;
                  }
                  Navigator.pop(context, q ?? l.qty);
                },
                child: const Text('Aceptar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
