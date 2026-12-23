import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'suppliers_screen.dart';
import 'widgets/date_field.dart';
import 'widgets/product_widgets.dart';

/// Entrada de mercadería: llegó más de un producto. Crea un lote.
class StockInScreen extends ConsumerStatefulWidget {
  const StockInScreen({super.key, required this.productId, this.packageId});
  final String productId;

  /// Presentación ya elegida (si se escaneó el código de la caja).
  final String? packageId;

  @override
  ConsumerState<StockInScreen> createState() => _StockInScreenState();
}

class _StockInScreenState extends ConsumerState<StockInScreen> {
  final _qty = TextEditingController();
  final _cost = TextEditingController();
  ProductPackage? _package;
  DateTime? _expiry;
  String? _supplierId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = ref.read(productDetailProvider(widget.productId)).value;
    for (final pk in d?.packages ?? const <ProductPackage>[]) {
      if (pk.id == widget.packageId) _package = pk;
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    super.dispose();
  }

  double get _units => (parseQty(_qty.text) ?? 0) * (_package?.units ?? 1);

  Future<void> _save() async {
    if (_units <= 0) {
      showSnack(context, 'Escriba cuánto llegó', error: true);
      return;
    }
    final cost = parseBsToCents(_cost.text);
    if (_cost.text.trim().isNotEmpty && cost == null) {
      showSnack(context, 'El costo no es un número válido', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(dbProvider)
          .receiveStock(
            productId: widget.productId,
            qty: _units,
            totalCostCents: cost,
            expiresAt: _expiry,
            supplierId: _supplierId,
          );
      if (!mounted) return;
      showSnack(context, 'Entrada guardada');
      context.pop();
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(productDetailProvider(widget.productId)).value;
    final suppliers = ref.watch(suppliersProvider).value ?? const [];
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Entrada de mercadería')),
        body: const DelayedLoading(),
      );
    }
    final p = d.product;
    final unitLabel = p.saleUnit == SaleUnit.kg ? 'kg' : 'unid.';
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      appBar: AppBar(title: const Text('Entrada de mercadería')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(p.fullName, style: Theme.of(context).textTheme.titleLarge),
          Text('Ahora hay ${formatQty(p.stock)} $unitLabel'),
          const SizedBox(height: 16),
          if (d.packages.isNotEmpty) ...[
            const Text('¿Cómo lo cuenta?'),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(p.saleUnit == SaleUnit.kg ? 'Kilos' : 'Unidades'),
                  selected: _package == null,
                  onSelected: (_) => setState(() => _package = null),
                ),
                for (final pk in d.packages)
                  ChoiceChip(
                    label: Text('${pk.name} (${formatQty(pk.units)})'),
                    selected: _package?.id == pk.id,
                    onSelected: (_) => setState(() => _package = pk),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _qty,
            keyboardType: decimal,
            decoration: InputDecoration(
              labelText: '¿Cuánto llegó? *',
              suffixText: _package?.name ?? unitLabel,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cost,
            keyboardType: decimal,
            decoration: const InputDecoration(
              labelText: '¿Cuánto pagó por todo?',
              hintText: 'Opcional',
              prefixText: 'Bs ',
            ),
          ),
          // Solo este resumen se redibuja al escribir.
          ListenableBuilder(
            listenable: Listenable.merge([_qty, _cost]),
            builder: (context, _) => _Summary(
              units: _units,
              costCents: parseBsToCents(_cost.text),
              product: p,
              unitLabel: unitLabel,
              showUnits: _package != null,
            ),
          ),
          const SizedBox(height: 12),
          ExpiryField(
            value: _expiry,
            onChanged: (v) => setState(() => _expiry = v),
          ),
          const SizedBox(height: 20),
          const Text('Proveedor (opcional)'),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final s in suppliers)
                ChoiceChip(
                  label: Text(s.name),
                  selected: _supplierId == s.id,
                  onSelected: (on) =>
                      setState(() => _supplierId = on ? s.id : null),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Nuevo'),
                onPressed: () async {
                  final id = await SupplierFormScreen.open(context);
                  if (id != null && mounted) setState(() => _supplierId = id);
                },
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.add_box_outlined),
            label: const Text('Guardar entrada'),
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.units,
    required this.costCents,
    required this.product,
    required this.unitLabel,
    required this.showUnits,
  });
  final double units;
  final int? costCents;
  final Product product;
  final String unitLabel;
  final bool showUnits;

  @override
  Widget build(BuildContext context) {
    if (units <= 0) return const SizedBox.shrink();
    final cost = costCents;
    final perUnit = cost == null || cost == 0 ? null : cost / units;
    final loss = perUnit != null && perUnit >= product.priceCents;
    final lines = [
      if (showUnits) 'Son ${formatQty(units)} $unitLabel',
      if (perUnit != null)
        'Le cuesta ${formatBs(perUnit.round())} y vende a '
            '${formatBs(product.priceCents)}',
      if (loss) '⚠️ Al precio actual no gana nada. Revise el precio de venta.',
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        lines.join('\n'),
        style: TextStyle(
          color: loss ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    );
  }
}
