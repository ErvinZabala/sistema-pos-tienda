import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/date_field.dart';
import 'widgets/product_widgets.dart';

const _reasons = ['Vencido', 'Dañado', 'Consumo propio', 'Otro'];

/// Ajustar stock: sacar algo que no se vendió, o corregir según un conteo.
/// Con [lotId] solo da de baja ese lote.
class StockAdjustScreen extends ConsumerStatefulWidget {
  const StockAdjustScreen({super.key, required this.productId, this.lotId});
  final String productId;
  final String? lotId;

  @override
  ConsumerState<StockAdjustScreen> createState() => _StockAdjustScreenState();
}

class _StockAdjustScreenState extends ConsumerState<StockAdjustScreen> {
  final _qty = TextEditingController();
  bool _counting = false;
  String? _reason;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.lotId == null) return;
    final lots = ref.read(lotsProvider(widget.productId)).value ?? const [];
    for (final l in lots) {
      if (l.lot.id != widget.lotId) continue;
      _qty.text = formatQty(l.lot.remainingQty);
      final expires = l.lot.expiresAt;
      if (expires != null && daysUntil(expires) < 0) _reason = 'Vencido';
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final q = parseQty(_qty.text);
    if (q == null || (!_counting && q <= 0)) {
      showSnack(context, 'Escriba la cantidad', error: true);
      return;
    }
    if (!_counting && _reason == null) {
      showSnack(context, 'Elija el motivo', error: true);
      return;
    }
    setState(() => _saving = true);
    final db = ref.read(dbProvider);
    try {
      if (_counting) {
        await db.setCountedStock(widget.productId, q);
      } else {
        await db.removeStock(
          productId: widget.productId,
          qty: q,
          reason: _reason!,
          lotId: widget.lotId,
        );
      }
      if (!mounted) return;
      showSnack(context, 'Stock actualizado');
      context.pop();
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(productDetailProvider(widget.productId)).value?.product;
    final oneLot = widget.lotId != null;
    final title = Text(oneLot ? 'Dar de baja lote' : 'Ajustar stock');
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const DelayedLoading(),
      );
    }
    final unitLabel = p.saleUnit == SaleUnit.kg ? 'kg' : 'unid.';
    LotView? lot;
    if (oneLot) {
      for (final l
          in ref.watch(lotsProvider(p.id)).value ?? const <LotView>[]) {
        if (l.lot.id == widget.lotId) lot = l;
      }
    }
    return Scaffold(
      appBar: AppBar(title: title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(p.fullName, style: Theme.of(context).textTheme.titleLarge),
          Text(
            lot == null
                ? 'Ahora hay ${formatQty(p.stock)} $unitLabel'
                : 'Quedan ${formatQty(lot.lot.remainingQty)} $unitLabel de este lote'
                      '${lot.lot.expiresAt == null ? '' : ' · ${expiryText(lot.lot.expiresAt!)}'}',
          ),
          const SizedBox(height: 16),
          if (!oneLot) ...[
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Sacar')),
                ButtonSegment(value: true, label: Text('Conteo')),
              ],
              selected: {_counting},
              onSelectionChanged: (s) => setState(() => _counting = s.first),
            ),
            const SizedBox(height: 8),
            Text(
              _counting
                  ? 'Cuente lo que hay en el estante y escriba el total.'
                  : 'Para lo que salió sin venderse. Se saca primero lo que vence antes.',
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _counting ? '¿Cuánto hay en total?' : '¿Cuánto sale?',
              suffixText: unitLabel,
            ),
          ),
          if (!_counting) ...[
            const SizedBox(height: 16),
            const Text('Motivo'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final r in _reasons)
                  ChoiceChip(
                    label: Text(r),
                    selected: _reason == r,
                    onSelected: (_) => setState(() => _reason = r),
                  ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Guardar'),
          ),
        ),
      ),
    );
  }
}
