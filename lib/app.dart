import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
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

final router = GoRouter(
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
    GoRoute(path: '/customize', builder: (_, _) => const CustomizeScreen()),
    GoRoute(path: '/send', builder: (_, _) => const SendScreen()),
    GoRoute(path: '/receive', builder: (_, _) => const ReceiveScreen()),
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

class App extends StatelessWidget {
  const App({super.key});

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
