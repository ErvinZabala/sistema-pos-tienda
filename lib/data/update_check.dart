import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Debe coincidir con `version` en pubspec.yaml (lo revisa una prueba).
const kAppVersion = '1.1.0';

const _releases =
    'https://api.github.com/repos/ErvinZabala/sistema-pos-tienda/releases/latest';
const _page =
    'https://github.com/ErvinZabala/sistema-pos-tienda/releases/latest';

typedef NewVersion = ({String version, Uri page});

/// "1.10.0" es más nueva que "1.9.2".
bool isNewer(String a, String b) {
  List<int> parts(String v) => [
    for (final x in v.split('.')) int.tryParse(x) ?? 0,
    0,
    0,
    0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

/// Pide a GitHub la última versión publicada. No envía ningún dato.
Future<String?> latestRelease() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(Uri.parse(_releases));
    request.headers.set('User-Agent', 'app');
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 10));
    final tag = (jsonDecode(body) as Map)['tag_name'] as String;
    return RegExp(r'^v?(\d+\.\d+\.\d+)$').firstMatch(tag)?.group(1);
  } catch (_) {
    return null; // Sin internet: se intenta la próxima vez.
  } finally {
    client.close(force: true);
  }
}

/// Versión nueva disponible, o null.
final updateProvider = NotifierProvider<UpdateCheck, NewVersion?>(
  UpdateCheck.new,
);

class UpdateCheck extends Notifier<NewVersion?> {
  static const _key = 'update_check';
  static const _every = Duration(hours: 12);

  @override
  NewVersion? build() => null;

  Future<void> check({
    Future<String?> Function() latest = latestRelease,
    DateTime? now,
  }) async {
    final db = ref.read(dbProvider);
    final today = now ?? DateTime.now();
    final saved = (await db.getSetting(_key))?.split('|');
    var version = saved?[1] ?? '';
    final last = DateTime.fromMillisecondsSinceEpoch(
      int.parse(saved?[0] ?? '0'),
    );
    if (today.difference(last).abs() > _every) {
      final found = await latest();
      if (found != null) {
        version = found;
        await db.saveSetting(_key, '${today.millisecondsSinceEpoch}|$version');
      }
    }
    state = version.isNotEmpty && isNewer(version, kAppVersion)
        ? (version: version, page: Uri.parse(_page))
        : null;
  }
}
