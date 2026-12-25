import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/cloud_config.dart';

/// Error de la nube con mensaje para mostrar.
class CloudException implements Exception {
  const CloudException(this.message, {this.offline = false});
  final String message;

  /// No se pudo llegar a la nube: no dice nada sobre la cuenta.
  final bool offline;

  static const noInternet = CloudException(
    'No hay conexión. Revise el internet y pruebe otra vez.',
    offline: true,
  );

  @override
  String toString() => message;
}

/// Mi lugar en una tienda, según la nube.
typedef CloudAccount = ({
  String memberId,
  String name,
  String role,
  String storeId,
  String storeName,
});

/// Lo que la app le pide a la nube. Separado para probar sin internet.
abstract class Cloud {
  bool get hasSession;

  /// Crea la cuenta y deja la sesión abierta. Devuelve false si el correo ya
  /// tenía una.
  Future<bool> signUp(String email, String password);
  Future<void> signIn(String email, String password);

  /// Solo en este celular; los demás siguen dentro.
  Future<void> signOut();
  Future<void> createStore(String storeName, String myName);
  Future<void> renameStore(String name);

  /// Null: esa cuenta no tiene tienda o se la quitaron.
  Future<CloudAccount?> myAccount();
}

class SupabaseCloud implements Cloud {
  static Future<void> init() => Supabase.initialize(
    url: kSupabaseUrl,
    publishableKey: kSupabaseKey,
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    debug: false,
  );

  SupabaseClient get _db => Supabase.instance.client;

  @override
  bool get hasSession => _db.auth.currentSession != null;

  @override
  Future<bool> signUp(String email, String password) async {
    try {
      final r = await _guard(
        () => _db.auth.signUp(email: email, password: password),
      );
      if (r.session == null) {
        // El proyecto pide confirmar por correo, y el plan gratis no envía.
        throw const CloudException(
          'Falta apagar "Confirm email" en Supabase para poder crear cuentas.',
        );
      }
      return true;
    } on _EmailTaken {
      return false;
    }
  }

  @override
  Future<void> signIn(String email, String password) => _guard(
    () => _db.auth.signInWithPassword(email: email, password: password),
  );

  @override
  Future<void> signOut() async {
    try {
      await _db.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Sin internet la sesión de este celular se borra igual.
    }
  }

  @override
  Future<void> createStore(String storeName, String myName) => _guard(
    () => _db.rpc<void>(
      'create_store',
      params: {'store_name': storeName, 'my_name': myName},
    ),
  );

  @override
  Future<void> renameStore(String name) =>
      _guard(() => _db.rpc<void>('rename_store', params: {'new_name': name}));

  @override
  Future<CloudAccount?> myAccount() async {
    final rows = await _guard(() => _db.rpc<List<dynamic>>('my_account'));
    if (rows.isEmpty) return null;
    final r = rows.first as Map<String, dynamic>;
    return (
      memberId: r['member_id'] as String,
      name: r['name'] as String,
      role: r['role'] as String,
      storeId: r['store_id'] as String,
      storeName: r['store_name'] as String,
    );
  }

  /// Traduce los errores de Supabase a algo que se entienda.
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(const Duration(seconds: 20));
    } on AuthRetryableFetchException {
      throw CloudException.noInternet;
    } on AuthException catch (e) {
      throw switch (e.code) {
        'user_already_exists' || 'email_exists' => const _EmailTaken(),
        'invalid_credentials' => const CloudException(
          'El correo o la contraseña no son correctos.',
        ),
        'weak_password' => const CloudException(
          'Esa contraseña es muy fácil. Use una más larga.',
        ),
        'email_address_invalid' ||
        'validation_failed' => const CloudException('Ese correo no es válido.'),
        'email_not_confirmed' => const CloudException(
          'Falta apagar "Confirm email" en Supabase.',
        ),
        'over_request_rate_limit' => const CloudException(
          'Demasiados intentos. Espere unos minutos.',
        ),
        _ => CloudException('No se pudo entrar: ${e.message}'),
      };
    } on PostgrestException catch (e) {
      throw CloudException(
        e.code == '42501'
            ? 'Su cuenta no tiene permiso para hacer eso.'
            : 'La nube respondió con un error: ${e.message}',
      );
    } on CloudException {
      rethrow;
    } catch (_) {
      throw CloudException.noInternet;
    }
  }
}

class _EmailTaken extends CloudException {
  const _EmailTaken() : super('Ese correo ya tiene una cuenta.');
}
