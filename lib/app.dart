import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'ui/home_screen.dart';
import 'ui/product_detail_screen.dart';
import 'ui/product_form_screen.dart';
import 'ui/scanner_screen.dart';
import 'ui/search_screen.dart';
import 'ui/section_screen.dart';

final router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
    GoRoute(
      path: '/search',
      builder: (_, s) =>
          SearchScreen(sectionId: s.uri.queryParameters['section']),
    ),
    GoRoute(
      path: '/scan',
      builder: (_, s) =>
          ScannerScreen(pickOnly: s.uri.queryParameters['mode'] == 'pick'),
    ),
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
      ),
    ),
    GoRoute(
      path: '/product/:id',
      builder: (_, s) => ProductDetailScreen(productId: s.pathParameters['id']!),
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
      title: kStoreName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: router,
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
