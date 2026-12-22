import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import 'widgets/number_pad.dart';
import 'widgets/product_widgets.dart';

/// Cobrar: forma de pago, con cuánto paga y el cambio.
class ChargeScreen extends ConsumerStatefulWidget {
  const ChargeScreen({super.key});

  @override
  ConsumerState<ChargeScreen> createState() => _ChargeScreenState();
}

class _ChargeScreenState extends ConsumerState<ChargeScreen> {
  PaymentMethod _method = PaymentMethod.cash;
  String _received = '';
  bool _saving = false;

  /// Resultado, una vez registrada la venta.
  ({int total, int change})? _done;

  Future<void> _save(List<SaleLine> cart) async {
    // Dos toques seguidos no deben registrar dos ventas.
    if (_saving) return;
    setState(() => _saving = true);
    final total = cartTotal(cart);
    final received = _method == PaymentMethod.cash
        ? parseBsToCents(_received)
        : null;
    try {
      await ref
          .read(dbProvider)
          .recordSale(lines: cart, payment: _method, receivedCents: received);
      ref.read(cartProvider.notifier).clear();
      if (!mounted) return;
      setState(
        () => _done = (total: total, change: (received ?? total) - total),
      );
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    if (done != null) return _Done(total: done.total, change: done.change);

    final cart = ref.watch(cartProvider);
    final total = cartTotal(cart);
    final theme = Theme.of(context);
    final cash = _method == PaymentMethod.cash;
    final received = parseBsToCents(_received);
    final missing = received != null && received < total;
    return Scaffold(
      appBar: AppBar(title: const Text('Cobrar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          // Una sola línea siempre: se achica si el monto es grande.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatBs(total),
              style: theme.textTheme.displayMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<PaymentMethod>(
            segments: const [
              ButtonSegment(
                value: PaymentMethod.cash,
                icon: Icon(Icons.payments_outlined),
                label: Text('Efectivo'),
              ),
              ButtonSegment(
                value: PaymentMethod.qr,
                icon: Icon(Icons.qr_code),
                label: Text('QR'),
              ),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          const SizedBox(height: 16),
          if (!cash)
            const Text(
              'Verifique que el pago haya llegado a la cuenta antes de registrar la venta.',
              textAlign: TextAlign.center,
            )
          else ...[
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final bill in const [10, 20, 50, 100, 200])
                  if (bill * 100 >= total)
                    ActionChip(
                      label: Text('Bs $bill'),
                      onPressed: () => setState(() => _received = '$bill'),
                    ),
              ],
            ),
            const SizedBox(height: 8),
            _Row(
              'Paga con',
              _received.isEmpty ? 'Justo' : 'Bs $_received',
              theme.textTheme.titleLarge,
            ),
            _Row(
              missing ? 'Falta' : 'Cambio',
              formatBs(received == null ? 0 : (received - total).abs()),
              theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: missing
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          // El teclado va fijo abajo: siempre se ve entero, aunque el
          // celular use letra grande.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (cash) ...[
                NumberPad(
                  text: _received,
                  onChanged: (t) => setState(() => _received = t),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton.icon(
                onPressed: _saving || cart.isEmpty || (cash && missing)
                    ? null
                    : () => _save(cart),
                icon: const Icon(Icons.check),
                label: const Text('Registrar venta'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, this.style);
  final String label;
  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(label, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(width: 12),
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(value, style: style),
        ),
      ),
    ],
  );
}

class _Done extends StatelessWidget {
  const _Done({required this.total, required this.change});
  final int total;
  final int change;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Venta registrada'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.check_circle,
                size: 88,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'Total ${formatBs(total)}',
                style: theme.textTheme.titleLarge,
              ),
              if (change > 0) ...[
                const SizedBox(height: 20),
                Text('Dé de cambio', style: theme.textTheme.titleMedium),
                FittedBox(
                  child: Text(
                    formatBs(change),
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: () => context.pop(),
                child: const Text('Nueva venta'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Ir al inicio'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
