import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'data/account.dart';
import 'data/backup.dart';
import 'data/opened_file.dart';
import 'data/sync.dart';
import 'data/worker_mode.dart';
import 'ui/account_screens.dart';
import 'ui/alerts_screen.dart';
import 'ui/audit_screen.dart';
import 'ui/backup_screen.dart';
import 'ui/charge_screen.dart';
import 'ui/customize_screen.dart';
import 'ui/home_screen.dart';
import 'ui/identify_screen.dart';
import 'ui/members_screen.dart';
import 'ui/menu_screen.dart';
import 'ui/missing_screen.dart';
import 'ui/prices_screen.dart';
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
  r'^/(audit|sales|suppliers|customize|send|receive|trash|worker|prices'
  r'|missing|backup)(/|$)'
  r'|^/product/new$|^/product/[^/]+/(edit|stock-in|stock-adjust)$',
);

/// Solo para una cuenta principal.
final _ownerOnly = RegExp(r'^/(customize|members)(/|$)');

final router = GoRouter(
  redirect: (context, state) {
    final actor = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(actorProvider);
    final path = state.uri.path;
    if (!actor.canEdit && _editorOnly.hasMatch(path)) return '/';
    if (!actor.canCustomize && _ownerOnly.hasMatch(path)) return '/';
    return null;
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
    GoRoute(path: '/menu', builder: (_, _) => const MenuScreen()),
    GoRoute(path: '/prices', builder: (_, _) => const PricesScreen()),
    GoRoute(path: '/missing', builder: (_, _) => const MissingScreen()),
    GoRoute(
      path: '/backup',
      builder: (_, s) => BackupScreen(path: s.extra as String?),
    ),
    GoRoute(path: '/unlock', builder: (_, _) => const UnlockScreen()),
    GoRoute(path: '/worker', builder: (_, _) => const WorkerModeScreen()),
    GoRoute(path: '/account', builder: (_, _) => const AccountScreen()),
    GoRoute(
      path: '/account/create',
      builder: (_, _) => const CreateStoreScreen(),
    ),
    GoRoute(path: '/account/join', builder: (_, _) => const JoinStoreScreen()),
    GoRoute(path: '/members', builder: (_, _) => const MembersScreen()),
    GoRoute(path: '/account/sign-in', builder: (_, _) => const SignInScreen()),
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
        initialName: s.uri.queryParameters['name'],
        missedId: s.uri.queryParameters['missed'],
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
    if (ref.read(canUnlockProvider)) await router.push<bool>('/unlock');
    if (!ref.read(canEditProvider)) return;
    router.push(
      await Backup.isBackup(path) ? '/backup' : '/receive',
      extra: path,
    );
  }

  @override
  void initState() {
    super.initState();
    final worker = ref.read(workerModeProvider.notifier);
    _life = AppLifecycleListener(
      onPause: () {
        worker.left();
        ref.read(syncProvider.notifier).stop();
      },
      onResume: () {
        ref.read(syncProvider.notifier).start().ignore();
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
    // Cerró sesión o le quitaron la cuenta: no se ve nada hasta entrar.
    final locked = ref.watch(
      accountProvider.select((a) => a?.signedOut ?? false),
    );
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
        child: SafeArea(
          top: false,
          left: false,
          right: false,
          child: Stack(
            children: [
              // Se conserva por debajo, sin poder verse ni tocarse.
              Offstage(offstage: locked, child: child),
              if (locked) const LockScreen(),
            ],
          ),
        ),
      ),
    );
  }
}
