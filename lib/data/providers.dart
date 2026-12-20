import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/database.dart';

/// Base de datos única de la app.
final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final sectionsProvider = StreamProvider<List<SectionWithCount>>(
    (ref) => ref.watch(dbProvider).watchSections());

final sectionProvider = StreamProvider.family<Section?, String>(
    (ref, id) => ref.watch(dbProvider).watchSection(id));

final sectionProductsProvider =
    StreamProvider.family<List<ProductListItem>, String>(
        (ref, sectionId) =>
            ref.watch(dbProvider).watchProductsInSection(sectionId));

final productDetailProvider = StreamProvider.family<ProductDetail?, String>(
    (ref, id) => ref.watch(dbProvider).watchProductDetail(id));

/// Búsqueda: (texto, sección opcional).
final searchProvider = StreamProvider.family<List<ProductListItem>,
        ({String query, String? sectionId})>(
    (ref, args) => ref
        .watch(dbProvider)
        .searchProducts(args.query, sectionId: args.sectionId));
