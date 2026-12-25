import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/cloud_config.dart';
import 'data/account.dart';
import 'data/cloud.dart';
import 'data/photo_storage.dart';
import 'data/sync.dart';
import 'data/update_check.dart';
import 'data/worker_mode.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  await PhotoStorage.init();
  if (kCloudEnabled) await SupabaseCloud.init();
  final container = ProviderContainer();
  // Antes de mostrar nada: decide si hay que entrar y con qué permisos, para
  // que no se vea abierto ni un instante.
  final account = container.read(accountProvider.notifier);
  await account.load();
  await container.read(workerModeProvider.notifier).load();
  runApp(UncontrolledProviderScope(container: container, child: const App()));
  container.read(syncProvider.notifier).start().ignore();
  container.read(updateProvider.notifier).check().ignore();
}
