import 'dart:io';
import 'dart:typed_data';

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

  /// Último cambio de la tienda; 0 si todavía no se compartió nada.
  int lastSeq,
});

/// Una cuenta de la tienda.
typedef CloudMember = ({String id, String name, String role, bool active});

/// Un código que todavía nadie usó.
typedef CloudInvite = ({String code, String name, String role});

typedef CloudPage = ({List<Map<String, dynamic>> rows, int last, bool more});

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

  /// Entrar a una tienda con el código que dio su cuenta principal.
  Future<void> joinStore(String code);
  Future<List<CloudMember>> members();
  Future<List<CloudInvite>> invites();
  Future<String> createInvite(String name, String role);
  Future<void> cancelInvite(String code);
  Future<void> setMember(CloudMember m);

  /// Envía cambios. [batch] repetido no se aplica dos veces.
  Future<List<Map<String, dynamic>>> push(
    String batch,
    List<Map<String, dynamic>> changes,
  );
  Future<CloudPage> pull(int after);
  Future<void> uploadPhoto(String storeId, String name, File file);

  /// Null si todavía nadie la subió.
  Future<Uint8List?> downloadPhoto(String storeId, String name);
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
      lastSeq: r['last_seq'] as int,
    );
  }

  @override
  Future<void> joinStore(String code) =>
      _guard(() => _db.rpc<void>('join_store', params: {'invite_code': code}));

  @override
  Future<List<CloudMember>> members() async => [
    for (final r in await _guard(
      () => _db
          .from('members')
          .select('id, name, role, active')
          .eq('active', true)
          .order('created_at'),
    ))
      (
        id: r['id'] as String,
        name: r['name'] as String,
        role: r['role'] as String,
        active: r['active'] as bool,
      ),
  ];

  @override
  Future<List<CloudInvite>> invites() async => [
    for (final r in await _guard(
      () => _db.from('invites').select('code, name, role').order('expires_at'),
    ))
      (
        code: r['code'] as String,
        name: r['name'] as String,
        role: r['role'] as String,
      ),
  ];

  @override
  Future<String> createInvite(String name, String role) => _guard(
    () => _db.rpc<String>(
      'create_invite',
      params: {'new_name': name, 'new_role': role},
    ),
  );

  @override
  Future<void> cancelInvite(String code) =>
      _guard(() => _db.rpc<void>('cancel_invite', params: {'old_code': code}));

  @override
  Future<void> setMember(CloudMember m) => _guard(
    () => _db.rpc<void>(
      'set_member',
      params: {
        'member': m.id,
        'new_name': m.name,
        'new_role': m.role,
        'new_active': m.active,
      },
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> push(
    String batch,
    List<Map<String, dynamic>> changes,
  ) async => [
    for (final r in await _guard(
      () => _db.rpc<List<dynamic>>(
        'push_changes',
        params: {'batch': batch, 'changes': changes},
      ),
    ))
      r as Map<String, dynamic>,
  ];

  @override
  Future<CloudPage> pull(int after) async {
    final r = await _guard(
      () => _db.rpc<Map<String, dynamic>>(
        'pull_changes',
        params: {'after': after},
      ),
    );
    return (
      rows: (r['rows'] as List).cast<Map<String, dynamic>>(),
      last: r['last'] as int,
      more: r['more'] as bool,
    );
  }

  @override
  Future<void> uploadPhoto(String storeId, String name, File file) =>
      _guard(() async {
        final type = name.endsWith('.png')
            ? 'image/png'
            : name.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
        try {
          await _db.storage
              .from('fotos')
              .upload(
                '$storeId/$name',
                file,
                fileOptions: FileOptions(contentType: type),
              );
        } on StorageException catch (e) {
          // Ya estaba: otro intento la había subido.
          if (e.statusCode != '409') rethrow;
        }
      });

  @override
  Future<Uint8List?> downloadPhoto(String storeId, String name) =>
      _guard(() async {
        try {
          return await _db.storage.from('fotos').download('$storeId/$name');
        } on StorageException {
          return null;
        }
      });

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
      throw CloudException(switch (e.code) {
        '42501' => 'Su cuenta no tiene permiso para hacer eso.',
        // Mensajes escritos para la persona en supabase/mi_tienda.sql.
        'P0001' => e.message,
        'PGRST202' => 'Falta ejecutar mi_tienda.sql en Supabase.',
        _ => 'La nube respondió con un error: ${e.message}',
      });
    } on StorageException catch (e) {
      throw CloudException('No se pudo guardar una foto: ${e.message}');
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
