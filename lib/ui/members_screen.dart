import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../data/account.dart';
import '../data/cloud.dart';
import '../data/providers.dart';
import 'widgets/product_widgets.dart';

String _what(String role) => switch (role) {
  'owner' => 'Todo, también las cuentas y el registro',
  'manager' => 'Todo, menos las cuentas y el registro de otros',
  _ => 'Consulta precios y vende',
};

String _pretty(String code) => '${code.substring(0, 5)}-${code.substring(5)}';

/// Las cuentas de la tienda: invitar, cambiar de tipo o quitar.
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  List<CloudMember>? _members;
  List<CloudInvite> _invites = [];
  String? _error;
  bool _busy = false;

  Cloud get _cloud => ref.read(cloudProvider)!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final (members, invites) = await (
        _cloud.members(),
        _cloud.invites(),
      ).wait;
      if (mounted) {
        setState(() {
          _members = members;
          _invites = invites;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Para ver las cuentas hace falta internet.');
      }
    }
  }

  Future<T?> _run<T>(Future<T> Function() action) async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      final r = await action();
      await _load();
      return r;
    } on CloudException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite() async {
    final m = await Navigator.of(
      context,
    ).push(MaterialPageRoute<CloudMember>(builder: (_) => const _MemberForm()));
    if (m == null || !mounted) return;
    final code = await _run(() => _cloud.createInvite(m.name, m.role));
    if (code != null && mounted) {
      await _showCode((code: code, name: m.name, role: m.role));
    }
  }

  Future<void> _showCode(CloudInvite i) => showDialog<void>(
    context: context,
    builder: (c) {
      final store = ref.read(storeNameProvider).value ?? kDefaultStoreName;
      final text =
          'Para entrar a "$store": abra la app Mi Tienda, toque los tres '
          'puntos, "Mi cuenta", "Me invitaron" y ponga este código: '
          '${_pretty(i.code)}. Vence en 2 días.';
      return AlertDialog(
        title: Text('Código para ${i.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              child: SelectableText(
                _pretty(i.code),
                style: Theme.of(c).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 2),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${roleLabel(i.role)}. Sirve una sola vez y vence en 2 días. '
              'Désela solo a esa persona.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _pretty(i.code)));
              Navigator.pop(c);
              showSnack(context, 'Código copiado');
            },
            child: const Text('Copiar'),
          ),
          FilledButton(
            onPressed: () => SharePlus.instance.share(ShareParams(text: text)),
            child: const Text('Enviar'),
          ),
        ],
      );
    },
  );

  Future<void> _edit(CloudMember m) async {
    final changed = await Navigator.of(context).push(
      MaterialPageRoute<CloudMember>(builder: (_) => _MemberForm(member: m)),
    );
    if (changed == null) return;
    await _run(() => _cloud.setMember(changed));
    // Si se cambió a sí misma, esta pantalla quizás ya no le toca.
    if (m.id == ref.read(accountProvider)?.memberId) {
      await ref.read(accountProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = _members;
    final me = ref.watch(accountProvider)?.memberId;
    return BusyGuard(
      busy: _busy,
      message: 'Guardando…',
      child: Scaffold(
        appBar: AppBar(title: const Text('Cuentas de la tienda')),
        body: _error != null
            ? Column(
                children: [
                  Expanded(
                    child: EmptyState(
                      icon: Icons.cloud_off_outlined,
                      message: _error!,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: OutlinedButton(
                      onPressed: _load,
                      child: const Text('Probar otra vez'),
                    ),
                  ),
                ],
              )
            : members == null
            ? const DelayedLoading()
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  SoftCard(
                    children: [
                      for (final (i, m) in members.indexed) ...[
                        if (i > 0) const Divider(),
                        ListTile(
                          leading: const Icon(Icons.person_outline),
                          title: Text(
                            m.id == me ? '${m.name} (usted)' : m.name,
                          ),
                          subtitle: Text(roleLabel(m.role)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _edit(m),
                        ),
                      ],
                    ],
                  ),
                  if (_invites.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Invitaciones sin usar',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SoftCard(
                      children: [
                        for (final i in _invites)
                          ListTile(
                            leading: const Icon(Icons.mail_outline),
                            title: Text(i.name),
                            subtitle: Text(
                              '${roleLabel(i.role)} · ${_pretty(i.code)}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Borrar invitación',
                              icon: const Icon(Icons.close),
                              onPressed: () =>
                                  _run(() => _cloud.cancelInvite(i.code)),
                            ),
                            onTap: () => _showCode(i),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
        floatingActionButton: members == null || _error != null
            ? null
            : FloatingActionButton.extended(
                onPressed: _invite,
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Agregar cuenta'),
              ),
      ),
    );
  }
}

/// Nombre y tipo de una cuenta, nueva o existente.
class _MemberForm extends ConsumerStatefulWidget {
  const _MemberForm({this.member});
  final CloudMember? member;

  @override
  ConsumerState<_MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends ConsumerState<_MemberForm> {
  late final _name = TextEditingController(text: widget.member?.name);
  late String _role = widget.member?.role ?? 'helper';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done({bool active = true}) {
    if (_name.text.trim().isEmpty) {
      showSnack(context, 'Escriba el nombre', error: true);
      return;
    }
    Navigator.pop<CloudMember>(context, (
      id: widget.member?.id ?? '',
      name: _name.text.trim(),
      role: _role,
      active: active,
    ));
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Quitar la cuenta de ${widget.member!.name}?'),
        content: const Text(
          'Cuando su celular tenga internet, ya no podrá entrar. Lo que hizo '
          'queda en el registro.',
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
    if (ok == true && mounted) _done(active: false);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.member != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Cuenta' : 'Agregar cuenta')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          TextField(
            controller: _name,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nombre'),
          ),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _role,
            onChanged: (v) => setState(() => _role = v!),
            child: SoftCard(
              children: [
                for (final (i, r) in const [
                  'helper',
                  'manager',
                  'owner',
                ].indexed) ...[
                  if (i > 0) const Divider(),
                  RadioListTile(
                    value: r,
                    title: Text(roleLabel(r)),
                    subtitle: Text(_what(r)),
                  ),
                ],
              ],
            ),
          ),
          if (editing) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                minimumSize: const Size(64, 52),
              ),
              onPressed: _remove,
              icon: const Icon(Icons.person_remove_outlined),
              label: const Text('Quitar esta cuenta'),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _done,
            child: Text(editing ? 'Guardar' : 'Crear código'),
          ),
        ),
      ),
    );
  }
}
