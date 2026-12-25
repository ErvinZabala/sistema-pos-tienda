import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/account.dart';
import '../data/cloud.dart';
import '../data/db/database.dart';
import '../data/providers.dart';
import '../data/sync.dart';
import 'audit_screen.dart' show dayLabel;
import 'widgets/product_widgets.dart';

/// Mi cuenta: crear la tienda, entrar o ver con quién se entró.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'Los productos se quedan en este celular, pero nadie podrá verlos '
          'hasta entrar otra vez. Para entrar hace falta internet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    context.go('/');
    await ref.read(accountProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Mi cuenta')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: account == null
            ? [
                Text(
                  'Use su tienda con cuentas',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Cada persona entra con la suya y el registro dice quién '
                  'hizo cada cambio. Lo que ya tiene en este celular se queda.',
                  style: muted,
                ),
                const SizedBox(height: 20),
                SoftCard(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.storefront,
                        color: theme.colorScheme.primary,
                      ),
                      title: const Text('Crear mi tienda'),
                      subtitle: const Text('Usted será la cuenta principal'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/account/create'),
                    ),
                    const Divider(),
                    ListTile(
                      leading: Icon(
                        Icons.login,
                        color: theme.colorScheme.primary,
                      ),
                      title: const Text('Me invitaron'),
                      subtitle: const Text('Tengo un código de la tienda'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/account/join'),
                    ),
                    const Divider(),
                    ListTile(
                      leading: Icon(
                        Icons.person_outline,
                        color: theme.colorScheme.primary,
                      ),
                      title: const Text('Ya tengo cuenta'),
                      subtitle: const Text('Entrar con correo y contraseña'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/account/sign-in'),
                    ),
                  ],
                ),
              ]
            : [
                SoftCard(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(account.name),
                      subtitle: Text(account.roleName),
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.storefront),
                      title: Text(
                        ref.watch(storeNameProvider).value ?? kDefaultStoreName,
                      ),
                      subtitle: const Text('Tienda'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const _SyncCard(),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: () => _signOut(context, ref),
                  icon: const Icon(Icons.logout),
                  label: const Text('Cerrar sesión'),
                ),
              ],
      ),
    );
  }
}

/// Cómo va lo compartido con los demás celulares.
class _SyncCard extends ConsumerWidget {
  const _SyncCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);
    final last = s.last;
    return SoftCard(
      children: [
        ListTile(
          leading: Icon(
            s.error != null ? Icons.cloud_off_outlined : Icons.cloud_outlined,
          ),
          title: Text(
            s.running
                ? 'Actualizando…'
                : last == null
                ? 'Todavía no se actualizó'
                : 'Actualizado: ${dayLabel(last)}, '
                      '${DateFormat.Hm('es').format(last)}',
          ),
          subtitle: Text(
            s.error ?? 'Los demás celulares reciben los cambios solos.',
          ),
          trailing: IconButton(
            tooltip: 'Actualizar ahora',
            onPressed: s.running
                ? null
                : () => ref.read(syncProvider.notifier).sync(),
            icon: const Icon(Icons.refresh),
          ),
        ),
      ],
    );
  }
}

/// Tapa toda la app cuando la sesión está cerrada. Tiene su propio Navigator
/// porque va por encima del de la app.
class LockScreen extends StatelessWidget {
  const LockScreen({super.key});

  @override
  Widget build(BuildContext context) => Navigator(
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      builder: (_) => const SignInScreen(locked: true),
    ),
  );
}

class CreateStoreScreen extends ConsumerStatefulWidget {
  const CreateStoreScreen({super.key});

  @override
  ConsumerState<CreateStoreScreen> createState() => _CreateStoreScreenState();
}

class _CreateStoreScreenState extends ConsumerState<CreateStoreScreen>
    with _Submit {
  final _form = GlobalKey<FormState>();
  late final _store = TextEditingController(
    text: ref.read(storeNameProvider).value ?? '',
  );
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    for (final c in [_store, _name, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    final ok = await submit(
      () => ref
          .read(accountProvider.notifier)
          .createStore(
            storeName: _store.text.trim(),
            myName: _name.text.trim(),
            email: _email.text.trim(),
            password: _password.text,
          ),
    );
    if (!ok || !mounted) return;
    ref.read(syncProvider.notifier).sync().ignore();
    showSnack(context, 'Su tienda ya está creada');
    context.go('/');
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Crear mi tienda',
    busy: busy,
    busyMessage: 'Creando su tienda…',
    formKey: _form,
    action: 'Crear tienda',
    onAction: _create,
    children: [
      TextFormField(
        controller: _store,
        maxLength: AppDatabase.maxStoreName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(labelText: 'Nombre de la tienda'),
        validator: _required('Escriba el nombre de la tienda'),
      ),
      TextFormField(
        controller: _name,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Su nombre',
          helperText: 'Así aparecerá en el registro de movimientos',
        ),
        validator: _required('Escriba su nombre'),
      ),
      _EmailField(_email),
      _PasswordField(
        _password,
        isNew: true,
        helper:
            'Mínimo 8 letras o números. Anótela en un lugar seguro: por '
            'ahora no se puede recuperar por correo.',
      ),
    ],
  );
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.locked = false});

  /// Se cerró la sesión de este celular: no hay a dónde volver.
  final bool locked;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> with _Submit {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_form.currentState!.validate()) return;
    final ok = await submit(
      () => ref
          .read(accountProvider.notifier)
          .signIn(_email.text.trim(), _password.text),
    );
    if (!ok || !mounted) return;
    ref.read(syncProvider.notifier).sync().ignore();
    // Bloqueada: al entrar, la app quita sola esta pantalla.
    if (!widget.locked) context.go('/');
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.locked ? 'Entrar a la tienda' : 'Entrar',
    busy: busy,
    busyMessage: 'Entrando…',
    formKey: _form,
    action: 'Entrar',
    onAction: _signIn,
    children: [_EmailField(_email), _PasswordField(_password, isNew: false)],
  );
}

/// Entrar por primera vez con el código que dio la cuenta principal.
class JoinStoreScreen extends ConsumerStatefulWidget {
  const JoinStoreScreen({super.key});

  @override
  ConsumerState<JoinStoreScreen> createState() => _JoinStoreScreenState();
}

class _JoinStoreScreenState extends ConsumerState<JoinStoreScreen>
    with _Submit {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (!_form.currentState!.validate()) return;
    final ok = await submit(
      () => ref
          .read(accountProvider.notifier)
          .joinStore(
            code: _code.text,
            email: _email.text.trim(),
            password: _password.text,
          ),
    );
    if (!ok || !mounted) return;
    ref.read(syncProvider.notifier).sync().ignore();
    showSnack(context, 'Listo. Los productos llegarán en un momento');
    context.go('/');
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Me invitaron',
    busy: busy,
    busyMessage: 'Entrando a la tienda…',
    formKey: _form,
    action: 'Entrar',
    onAction: _join,
    children: [
      TextFormField(
        controller: _code,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Código',
          hintText: 'XXXXX-XXXXX',
        ),
        validator: _required('Escriba el código que le dieron'),
      ),
      _EmailField(_email),
      _PasswordField(
        _password,
        isNew: true,
        helper:
            'Elija una suya, de 8 letras o números o más. Anótela en un lugar '
            'seguro.',
      ),
    ],
  );
}

/// Envía un formulario: bloquea mientras espera y muestra el error.
mixin _Submit<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  bool busy = false;

  Future<bool> submit(Future<void> Function() action) async {
    if (busy) return false;
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    try {
      await action();
      return true;
    } on ReplaceShopNeeded {
      if (!mounted) return false;
      if (await _confirmReplace() == true) {
        busy = false;
        return submit(ref.read(accountProvider.notifier).replaceShop);
      }
      await ref.read(accountProvider.notifier).cancelReplace();
      return false;
    } on CloudException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool?> _confirmReplace() => showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Este celular ya tiene productos'),
      content: const Text(
        'Al entrar se BORRAN de este celular sus productos, stock y ventas, y '
        'se ponen los de la tienda. No se puede deshacer.\n\n'
        'Si quiere conservarlos, cancele y haga antes una copia de seguridad.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Borrar y entrar'),
        ),
      ],
    ),
  );
}

class _FormPage extends StatelessWidget {
  const _FormPage({
    required this.title,
    required this.busy,
    required this.busyMessage,
    required this.formKey,
    required this.action,
    required this.onAction,
    required this.children,
  });
  final String title;
  final bool busy;
  final String busyMessage;
  final GlobalKey<FormState> formKey;
  final String action;
  final VoidCallback onAction;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: BusyGuard(
      busy: busy,
      message: busyMessage,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Form(
          key: formKey,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                for (final c in children) ...[c, const SizedBox(height: 14)],
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(onPressed: onAction, child: Text(action)),
          ),
        ),
      ),
    ),
  );
}

FormFieldValidator<String> _required(String message) =>
    (v) => v!.trim().isEmpty ? message : null;

class _EmailField extends StatelessWidget {
  const _EmailField(this.controller);
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.emailAddress,
    autofillHints: const [AutofillHints.email],
    autocorrect: false,
    textInputAction: TextInputAction.next,
    decoration: const InputDecoration(labelText: 'Correo'),
    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v!.trim())
        ? null
        : 'Escriba un correo válido',
  );
}

class _PasswordField extends StatefulWidget {
  const _PasswordField(this.controller, {required this.isNew, this.helper});
  final TextEditingController controller;
  final bool isNew;
  final String? helper;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: !_visible,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    decoration: InputDecoration(
      labelText: 'Contraseña',
      helperText: widget.helper,
      helperMaxLines: 4,
      suffixIcon: IconButton(
        tooltip: _visible ? 'Ocultar' : 'Mostrar',
        onPressed: () => setState(() => _visible = !_visible),
        icon: Icon(
          _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ),
    validator: (v) => widget.isNew && v!.length < 8
        ? 'Use al menos 8 letras o números'
        : v!.isEmpty
        ? 'Escriba su contraseña'
        : null,
  );
}
