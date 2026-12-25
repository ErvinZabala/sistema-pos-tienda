import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/text_utils.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

/// Cambiar muchos precios sin entrar producto por producto.
class PricesScreen extends ConsumerStatefulWidget {
  const PricesScreen({super.key});

  @override
  ConsumerState<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends ConsumerState<PricesScreen> {
  List<ProductListItem>? _items;
  Set<String> _otherPrices = {};
  final _fields = <String, TextEditingController>{};
  String? _sectionId;
  String _query = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(dbProvider);
    final items = await db.allProductItems();
    final other = await db.idsWithOtherPrices();
    items.sort(
      (a, b) =>
          normalize(a.product.fullName)
              .compareTo(normalize(b.product.fullName)),
    );
    if (!mounted) return;
    setState(() {
      _items = items;
      _otherPrices = other;
      for (final i in items) {
        _fields[i.product.id] = TextEditingController(
          text: centsToInput(i.product.priceCents),
        );
      }
    });
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<ProductListItem> get _visible {
    final words = normalize(_query).split(' ').where((w) => w.isNotEmpty);
    return [
      for (final i in _items!)
        if ((_sectionId == null || i.section.id == _sectionId) &&
            words.every(i.product.searchText.contains))
          i,
    ];
  }

  /// Precio escrito; null si no se entiende.
  int? _typed(Product p) => parseBsToCents(_fields[p.id]!.text);

  Map<String, int?> get _changes => {
    for (final i in _items!)
      if (_typed(i.product) != i.product.priceCents)
        i.product.id: _typed(i.product),
  };

  Future<void> _adjustAll() async {
    final list = _visible;
    final change = await showDialog<({double percent, int cents})>(
      context: context,
      builder: (_) => _AdjustDialog(count: list.length),
    );
    if (change == null || !mounted) return;
    setState(() {
      for (final i in list) {
        _fields[i.product.id]!.text = centsToInput(
          adjustPrice(
            i.product.priceCents,
            percent: change.percent,
            addCents: change.cents,
          ),
        );
      }
    });
  }

  Future<void> _save() async {
    final changes = _changes;
    final bad = [
      for (final i in _items!)
        if (changes.containsKey(i.product.id) &&
            (changes[i.product.id] ?? 0) <= 0)
          i.product.fullName,
    ];
    if (bad.isNotEmpty) {
      showSnack(context, 'Revise el precio de ${bad.first}', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final n = await ref.read(dbProvider).changePrices({
        for (final e in changes.entries) e.key: e.value!,
      });
      if (!mounted) return;
      showSnack(context, n == 1 ? '1 precio cambiado' : '$n precios cambiados');
      context.pop();
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin guardar?'),
        content: const Text('Los precios que cambió no se guardarán.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Quedarme'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_items == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cambiar precios')),
        body: const DelayedLoading(),
      );
    }
    final sections = {for (final i in _items!) i.section.id: i.section};
    final list = _visible;
    final n = _changes.length;
    return PopScope(
      canPop: n == 0 || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Cambiar precios'),
          actions: [
            IconButton(
              tooltip: 'Subir o bajar todos',
              onPressed: list.isEmpty ? null : _adjustAll,
              icon: const Icon(Icons.percent),
            ),
          ],
        ),
        body: _items!.isEmpty
            ? const EmptyState(
                icon: Icons.sell_outlined,
                message: 'Todavía no hay productos.',
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Buscar producto…',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final (id, name) in [
                          (null, 'Todas'),
                          for (final s in sections.values) (s.id, s.name),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(name),
                              selected: _sectionId == id,
                              onSelected: (_) =>
                                  setState(() => _sectionId = id),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _PriceRow(
                        key: ValueKey(list[i].product.id),
                        item: list[i],
                        controller: _fields[list[i].product.id]!,
                        otherPrices: _otherPrices.contains(list[i].product.id),
                        onChanged: () => setState(() {}),
                      ),
                    ),
                  ),
                ],
              ),
        bottomNavigationBar: n == 0
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save),
                    label: Text(
                      n == 1 ? 'Guardar 1 precio' : 'Guardar $n precios',
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    super.key,
    required this.item,
    required this.controller,
    required this.otherPrices,
    required this.onChanged,
  });
  final ProductListItem item;
  final TextEditingController controller;
  final bool otherPrices;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = item.product;
    final scheme = Theme.of(context).colorScheme;
    final changed = parseBsToCents(controller.text) != p.priceCents;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.fullName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (changed)
                  Text(
                    'Antes: ${formatBs(p.priceCents)}',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (p.brand != null)
                  Text(
                    p.brand!,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                if (changed && otherPrices)
                  Text(
                    'También tiene precio por caja o por mayor: cámbielo en '
                    'su ficha.',
                    style: TextStyle(color: scheme.error),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 124,
            child: TextField(
              controller: controller,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                prefixText: 'Bs ',
                suffixText: p.saleUnit == SaleUnit.kg ? '/kg' : null,
              ),
              onTap: () => controller.selection = TextSelection(
                baseOffset: 0,
                extentOffset: controller.text.length,
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cuánto subir o bajar: en Bs o en porcentaje.
class _AdjustDialog extends StatefulWidget {
  const _AdjustDialog({required this.count});
  final int count;

  @override
  State<_AdjustDialog> createState() => _AdjustDialogState();
}

class _AdjustDialogState extends State<_AdjustDialog> {
  final _amount = TextEditingController();
  bool _percent = false;
  bool _up = true;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _apply() {
    final v = parseQty(_amount.text) ?? 0;
    if (v <= 0 || (_percent && v > (_up ? 500 : 90))) {
      setState(() => _error = 'Revise la cantidad');
      return;
    }
    final signed = _up ? v : -v;
    Navigator.pop(context, (
      percent: _percent ? signed : 0.0,
      cents: _percent ? 0 : (signed * 100).round(),
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.count == 1
          ? 'Cambiar 1 precio'
          : 'Cambiar ${widget.count} precios',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Subir')),
              ButtonSegment(value: false, label: Text('Bajar')),
            ],
            selected: {_up},
            onSelectionChanged: (s) => setState(() => _up = s.first),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Bs')),
              ButtonSegment(value: true, label: Text('%')),
            ],
            selected: {_percent},
            onSelectionChanged: (s) => setState(() => _percent = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _percent ? 'Porcentaje' : 'Monto en Bs',
              errorText: _error,
            ),
            onSubmitted: (_) => _apply(),
          ),
          const SizedBox(height: 10),
          const Text(
            'Cambia los que ve en la lista. Podrá revisarlos antes de guardar.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Calcular')),
    ],
  );
}
