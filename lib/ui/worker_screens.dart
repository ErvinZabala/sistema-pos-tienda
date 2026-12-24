import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db/database.dart';
import '../data/worker_mode.dart';
import 'widgets/product_widgets.dart';

/// Pide el PIN. Al acertar vuelve a la pantalla de antes, ya con permisos.
class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});

  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  String? _error;

  Future<void> _try(String pin) async {
    try {
      await ref.read(workerModeProvider.notifier).unlock(pin);
      if (mounted) context.pop(true);
    } on DbValidationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _forgot() async {
    final ok = await Navigator.of(context)
        .push(MaterialPageRoute<bool>(builder: (_) => const _RecoverScreen()));
    if (ok == true && mounted) {
      context.pop(true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Entrar con PIN')),
    body: PinPad(
      title: 'Ponga el PIN',
      message: _error,
      isError: _error != null,
      onDone: _try,
      footer: TextButton(
        onPressed: _forgot,
        child: const Text('Olvidé el PIN'),
      ),
    ),
  );
}

class _RecoverScreen extends ConsumerStatefulWidget {
  const _RecoverScreen();

  @override
  ConsumerState<_RecoverScreen> createState() => _RecoverScreenState();
}

class _RecoverScreenState extends ConsumerState<_RecoverScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    try {
      await ref.read(workerModeProvider.notifier).recover(_code.text);
      if (!mounted) return;
      showSnack(context, 'Ya puede cambiar el PIN en ⋮ → Modo trabajador');
      Navigator.pop(context, true);
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Olvidé el PIN')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const Text(
          'Escriba el código de 8 números que anotó al activar el modo '
          'trabajador.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Código'),
        ),
      ],
    ),
    bottomNavigationBar: _BottomButton(label: 'Entrar', onPressed: _enter),
  );
}

enum _Step { info, pin, repeat, code }

/// Activar, cambiar o quitar el modo trabajador.
class WorkerModeScreen extends ConsumerStatefulWidget {
  const WorkerModeScreen({super.key});

  @override
  ConsumerState<WorkerModeScreen> createState() => _WorkerModeScreenState();
}

class _WorkerModeScreenState extends ConsumerState<WorkerModeScreen> {
  late final _name = TextEditingController(
    text: ref.read(workerModeProvider.notifier).workerName,
  );
  _Step _step = _Step.info;
  String _pin = '';
  String? _message;
  String _code = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _choosePin() {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = _Step.pin;
      _message = null;
    });
  }

  Future<void> _picked(String pin) async => setState(() {
    _pin = pin;
    _message = null;
    _step = _Step.repeat;
  });

  Future<void> _repeated(String pin) async => setState(() {
    if (pin == _pin) {
      _code = WorkerMode.newRecoveryCode();
      _step = _Step.code;
    } else {
      _message = 'No coinciden. Elija el PIN otra vez.';
      _step = _Step.pin;
    }
  });

  Future<void> _activate() async {
    await ref
        .read(workerModeProvider.notifier)
        .activate(name: _name.text, pin: _pin, recoveryCode: _code);
    if (!mounted) return;
    showSnack(context, 'Modo trabajador activado');
    context.go('/');
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Quitar el modo trabajador?'),
        content: const Text(
          'Cualquiera que abra la app en este celular podrá cambiar precios '
          'y productos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(workerModeProvider.notifier).deactivate();
    if (!mounted) return;
    showSnack(context, 'Modo trabajador quitado');
    context.go('/');
  }

  void _back() => setState(() {
    _step = _step == _Step.pin ? _Step.info : _Step.pin;
    _message = null;
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == _Step.info,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Modo trabajador')),
      body: switch (_step) {
        _Step.info => _info(context),
        _Step.pin => PinPad(
          key: const ValueKey('pin'),
          title: 'Elija un PIN de 4 números',
          message: _message ?? 'No se lo diga a los trabajadores',
          isError: _message != null,
          onDone: _picked,
        ),
        _Step.repeat => PinPad(
          key: const ValueKey('repeat'),
          title: 'Repita el PIN',
          onDone: _repeated,
        ),
        _Step.code => _codeStep(context),
      },
      bottomNavigationBar: switch (_step) {
        _Step.info => _BottomButton(
          label: ref.read(workerModeProvider) == Access.open
              ? 'Elegir PIN'
              : 'Cambiar nombre y PIN',
          onPressed: _choosePin,
        ),
        _Step.code => _BottomButton(
          label: 'Ya lo anoté: activar',
          onPressed: _activate,
        ),
        _ => null,
      },
    ),
  );

  Widget _info(BuildContext context) {
    final theme = Theme.of(context);
    final active = ref.read(workerModeProvider) != Access.open;
    Widget line(IconData icon, String text) => ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(text),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(
          active
              ? 'Está activado en este celular.'
              : 'Para el celular que usan los trabajadores.',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        SoftCard(
          children: [
            line(Icons.photo_camera_outlined, 'Consultan precios y venden'),
            const Divider(),
            line(Icons.lock_outline, 'Para cambiar algo hay que poner el PIN'),
            const Divider(),
            line(
              Icons.timer_outlined,
              'Se bloquea solo al cerrar la app o tras 5 minutos fuera de ella',
            ),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _name,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nombre del trabajador (opcional)',
            helperText: 'Aparecerá en las ventas que haga',
          ),
        ),
        if (active) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _remove,
            icon: const Icon(Icons.lock_open),
            label: const Text('Quitar modo trabajador'),
          ),
        ],
      ],
    );
  }

  Widget _codeStep(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text('Anote este código', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text(
          'Es la única forma de entrar si olvida el PIN. Guárdelo en un papel, '
          'fuera de este celular.',
        ),
        const SizedBox(height: 20),
        SoftCard(
          padding: const EdgeInsets.all(20),
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${_code.substring(0, 4)} ${_code.substring(4)}',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BottomButton extends StatelessWidget {
  const _BottomButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: FilledButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

/// Teclado propio para el PIN: aparece al instante y con botones grandes.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onDone,
    this.message,
    this.isError = false,
    this.footer,
  });
  final String title;
  final String? message;
  final bool isError;

  /// Se llama al completar los 4 números; después el teclado queda vacío.
  final Future<void> Function(String pin) onDone;
  final Widget? footer;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _checking = false;

  Future<void> _tap(String digit) async {
    if (_checking || _pin.length >= WorkerMode.pinLength) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += digit);
    if (_pin.length < WorkerMode.pinLength) return;
    _checking = true;
    await widget.onDone(_pin);
    if (mounted) {
      setState(() {
        _pin = '';
        _checking = false;
      });
    }
  }

  void _erase() {
    if (_checking || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget key(String d) => Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _tap(d),
          child: SizedBox(
            height: 64,
            child: Center(child: Text(d, style: theme.textTheme.headlineSmall)),
          ),
        ),
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            children: [
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                widget.message ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: widget.isError
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                label: '${_pin.length} de ${WorkerMode.pinLength} números',
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < WorkerMode.pinLength; i++)
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? scheme.primary : null,
                          border: Border.all(color: scheme.primary, width: 2),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              for (final row in const ['123', '456', '789'])
                Row(
                  children: [
                    for (final d in row.split('')) Expanded(child: key(d)),
                  ],
                ),
              Row(
                children: [
                  const Spacer(),
                  Expanded(child: key('0')),
                  Expanded(
                    child: IconButton(
                      tooltip: 'Borrar',
                      onPressed: _erase,
                      icon: const Icon(Icons.backspace_outlined),
                    ),
                  ),
                ],
              ),
              if (widget.footer != null) ...[
                const SizedBox(height: 8),
                widget.footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
