import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'data/photo_storage.dart';
import 'data/worker_mode.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  await PhotoStorage.init();
  final container = ProviderContainer();
  // Antes de mostrar nada, para que no se vea abierto ni un instante.
  await container.read(workerModeProvider.notifier).load();
  runApp(UncontrolledProviderScope(container: container, child: const App()));
}
