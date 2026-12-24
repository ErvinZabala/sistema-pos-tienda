import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'data/opened_file.dart';
import 'data/worker_mode.dart';
import 'ui/alerts_screen.dart';
import 'ui/audit_screen.dart';
import 'ui/charge_screen.dart';
import 'ui/customize_screen.dart';
import 'ui/home_screen.dart';
import 'ui/identify_screen.dart';
import 'ui/product_detail_screen.dart';
import 'ui/product_form_screen.dart';
import 'ui/receive_screen.dart';
import 'ui/sale_screen.dart';
import 'ui/sales_screen.dart';
import 'ui/scanner_screen.dart';
import 'ui/search_screen.dart';
import 'ui/section_screen.dart';
import 'ui/send_screen.dart';
import 'ui/stock_adjust_screen.dart';
import 'ui/stock_in_screen.dart';
import 'ui/suppliers_screen.dart';
import 'ui/trash_screen.dart';
import 'ui/widgets/product_widgets.dart';
import 'ui/worker_screens.dart';

/// Pantallas que un trabajador no puede abrir sin el PIN.
final _editorOnly = RegExp(
  r'^/(audit|sales|suppliers|customize|send|receive|trash|worker)(/|$)'
  r'|^/product/new$|^/product/[^/]+/(edit|stock-in|stock-adjust)$',
);

final router = GoRouter(
  redirect: (context, state) {
    final canEdit = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(canEditProvider);
    return !canEdit && _editorOnly.hasMatch(state.uri.path) ? '/' : null;
  },
  routes: [
    GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: '/search',
      builder: (_, s) => SearchScreen(
        sectionId: s.uri.queryParameters['section'],
        forSale: s.uri.queryParameters['mode'] == 'sale',
      ),
    ),
    GoRoute(
      path: '/scan',
      builder: (_, s) => ScannerScreen(
        pickOnly: s.uri.queryParameters['mode'] == 'pick',
        forSale: s.uri.queryParameters['mode'] == 'sale',
      ),
    ),
    GoRoute(
      path: '/identify',
      builder: (_, s) =>
          IdentifyScreen(forSale: s.uri.queryParameters['mode'] == 'sale'),
    ),
    GoRoute(path: '/audit', builder: (_, _) => const AuditScreen()),
    GoRoute(path: '/sale', builder: (_, _) => const SaleScreen()),
    GoRoute(path: '/sale/charge', builder: (_, _) => const ChargeScreen()),
    GoRoute(path: '/sales', builder: (_, _) => const SalesScreen()),
    GoRoute(
      path: '/sales/:id',
      builder: (_, s) => SaleDetailScreen(saleId: s.pathParameters['id']!),
    ),
    GoRoute(path: '/alerts', builder: (_, _) => const AlertsScreen()),
    GoRoute(path: '/suppliers', builder: (_, _) => const SuppliersScreen()),
    GoRoute(path: '/unlock', builder: (_, _) => const UnlockScreen()),
    GoRoute(path: '/worker', builder: (_, _) => const WorkerModeScreen()),
    GoRoute(path: '/customize', builder: (_, _) => const CustomizeScreen()),
    GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
    GoRoute(
      path: '/receive',
      builder: (_, s) => ReceiveScreen(path: s.extra as String?),
    ),
    GoRoute(path: '/trash', builder: (_, _) => const TrashScreen()),
    GoRoute(
      path: '/section/:id',
      builder: (_, s) => SectionScreen(sectionId: s.pathParameters['id']!),
    ),
    // /product/new debe ir antes que /product/:id
    GoRoute(
      path: '/product/new',
      builder: (_, s) => ProductFormScreen(
        initialSectionId: s.uri.queryParameters['section'],
        initialBarcode: s.uri.queryParameters['barcode'],
        initialPhoto: s.uri.queryParameters['photo'],
        likeProductId: s.uri.queryParameters['like'],
      ),
    ),
    GoRoute(
      path: '/product/:id',
      builder: (_, s) => ProductDetailScreen(
        productId: s.pathParameters['id']!,
        packageId: s.uri.queryParameters['package'],
      ),
    ),
    GoRoute(
      path: '/product/:id/stock-in',
      builder: (_, s) => StockInScreen(
        productId: s.pathParameters['id']!,
        packageId: s.uri.queryParameters['package'],
      ),
    ),
    GoRoute(
      path: '/product/:id/stock-adjust',
      builder: (_, s) => StockAdjustScreen(
        productId: s.pathParameters['id']!,
        lotId: s.uri.queryParameters['lot'],
      ),
    ),
    GoRoute(
      path: '/product/:id/edit',
      builder: (_, s) => ProductFormScreen(productId: s.pathParameters['id']),
    ),
  ],
);

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  late final AppLifecycleListener _life;

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _receive(String path) async {
    if (!ref.read(canEditProvider)) {
      final ok = await router.push<bool>('/unlock');
      if (ok != true) return;
    }
    router.push('/receive', extra: path);
  }

  @override
  void initState() {
    super.initState();
    final worker = ref.read(workerModeProvider.notifier);
    _life = AppLifecycleListener(
      onPause: worker.left,
      onResume: () {
        if (!worker.cameBack()) return;
        // Cierra también formularios y avisos que quedaron abiertos encima.
        router.routerDelegate.navigatorKey.currentState?.popUntil(
          (r) => r.settings is Page,
        );
        router.go('/');
      },
    );
    // Encima de lo que esté abierto, para no perder un formulario a medias.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => OpenedFile.listen(
        onFile: _receive,
        onError: () {
          final c = router.routerDelegate.navigatorKey.currentContext;
          if (c == null || !c.mounted) return;
          showSnack(
            c,
            'No se pudo abrir el archivo. Descárguelo otra vez.',
            error: true,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: router,
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Android dibuja la app detrás de los botones del sistema (◀ ● ■).
      // Esto deja toda la app por encima de ellos: listas, formularios,
      // botones flotantes y hojas inferiores.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(top: false, left: false, right: false, child: child!),
      ),
    );
  }
}
