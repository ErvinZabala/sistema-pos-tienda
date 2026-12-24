import 'dart:io';

import 'package:drift/drift.dart';

import '../../core/text_utils.dart';
import '../transfer_file.dart';
import 'audit.dart';
import 'database.dart';

/// Qué pasa con un producto del archivo en este celular.
enum IncomingKind {
  /// No está: se agrega.
  added,

  /// Está con otro precio (puede tener además otros cambios).
  price,

  /// Mismo precio, cambió otra cosa (nombre, foto, sección…).
  other,

  /// Está en la papelera de este celular.
  trashed,

  /// Igual: no hay nada que hacer.
  same,
}

class IncomingItem {
  IncomingItem(
    this.incoming,
    this.kind, {
    this.local,
    this.localIsNewer = false,
    this.sectionName = '',
    this.newSection = false,
    this.changes = const [],
  });

  /// Sección en la que quedará.
  final String sectionName;

  /// Esa sección no existe en este celular: se creará.
  final bool newSection;

  /// Qué cambia además del precio ("nombre", "foto"…).
  final List<String> changes;
  final TransferProduct incoming;
  final IncomingKind kind;

  /// El producto de este celular que le corresponde.
  final Product? local;

  /// El de este celular se cambió después que el del archivo.
  final bool localIsNewer;

  /// Lo que se marca de entrada: todo menos lo que podría pisar algo mejor.
  bool get suggested =>
      kind != IncomingKind.same &&
      kind != IncomingKind.trashed &&
      !localIsNewer;
}

/// Enviar y recibir productos por archivo.
extension TransferOps on AppDatabase {
  void _checkAllowed() {
    if (!actor.canTransfer) {
      throw DbValidationException(
        'Solo la dueña o el encargado pueden enviar y recibir productos.',
      );
    }
  }

  /// Última vez que alguien cambió la ficha de cada producto. No se usa
  /// `updatedAt` porque también cambia con cada venta.
  Future<Map<String, DateTime>> productChangeDates() async {
    final last = auditEntries.at.max();
    final rows =
        await (selectOnly(auditEntries)
              ..addColumns([auditEntries.entityId, last])
              ..where(auditEntries.entityType.equals('product'))
              ..groupBy([auditEntries.entityId]))
            .get();
    return {
      for (final r in rows) r.read(auditEntries.entityId)!: r.read(last)!,
    };
  }

  /// Productos activos creados o cambiados desde [since].
  Future<Set<String>> productIdsChangedSince(DateTime since) async {
    final dates = await productChangeDates();
    return {
      for (final it in await allProductItems())
        if (!(dates[it.product.id] ?? it.product.createdAt).isBefore(since))
          it.product.id,
    };
  }

  /// Prepara el contenido del archivo con los productos [ids].
  Future<TransferFile> buildTransfer(
    Set<String> ids, {
    required bool withPhotos,
  }) async {
    _checkAllowed();
    final dates = await productChangeDates();
    final prints = <String, List<PhotoFingerprint>>{};
    for (final f in await activeFingerprints()) {
      (prints[f.productId] ??= []).add(f);
    }
    final sectionsById = <String, Section>{};
    final out = <TransferProduct>[];
    for (final id in ids) {
      final d = await watchProductDetail(id).first;
      if (d == null) continue;
      final p = d.product;
      sectionsById[d.section.id] = d.section;
      out.add(
        TransferProduct(
          id: p.id,
          sectionId: p.sectionId,
          name: p.name,
          brand: p.brand,
          presentation: p.presentation,
          barcode: p.barcode,
          priceCents: p.priceCents,
          saleUnit: p.saleUnit,
          minStock: p.minStock,
          location: p.location,
          changedAt: dates[p.id] ?? p.createdAt,
          photos: withPhotos
              ? [for (final x in d.photos) x.localPath]
              : const [],
          packages: [
            for (final x in d.packages)
              PackageDraft(
                name: x.name,
                units: x.units,
                priceCents: x.priceCents,
                barcode: x.barcode,
              ),
          ],
          tiers: [
            for (final t in d.tiers)
              (minQty: t.minQty, unitPriceCents: t.unitPriceCents),
          ],
          prints: [
            for (final f in prints[p.id] ?? const <PhotoFingerprint>[])
              (
                photo: withPhotos ? f.photoPath : null,
                histogram: f.histogram,
                text: f.ocrText,
                shape: f.shape,
              ),
          ],
        ),
      );
    }
    if (out.isEmpty) {
      throw DbValidationException('No hay productos para enviar.');
    }
    return TransferFile(
      createdAt: DateTime.now(),
      author: actor.name,
      withPhotos: withPhotos,
      sections: [
        for (final s in sectionsById.values)
          TransferSection(id: s.id, name: s.name, icon: s.icon, color: s.color),
      ],
      products: out,
    );
  }

  /// Compara el archivo con lo que hay, sin guardar nada.
  Future<List<IncomingItem>> compareTransfer(TransferFile file) async {
    final all = await select(products).get();
    final byId = {for (final p in all) p.id: p};
    final byKey = <String, Product>{};
    for (final p in all) {
      if (p.deletedAt == null) {
        byKey.putIfAbsent(_key(p.name, p.brand, p.presentation), () => p);
      }
    }
    final dates = await productChangeDates();
    final sectionMap = await _matchSections(file.sections);
    // El nombre que tiene aquí; si no existe, el que trae el archivo.
    final here = {for (final s in await allSections()) s.id: s.name};
    final names = {
      for (final s in file.sections) s.id: here[sectionMap[s.id]] ?? s.name,
    };
    // Los que coinciden por id se reservan primero, para que otro producto
    // del archivo con el mismo nombre no caiga sobre ellos.
    final used = {
      for (final x in file.products)
        if (byId.containsKey(x.id)) x.id,
    };
    final out = <IncomingItem>[];
    final seen = <String>{};
    for (final x in file.products) {
      if (!seen.add(x.id)) continue;
      var local = byId[x.id];
      if (local == null) {
        final same = byKey[_key(x.name, x.brand, x.presentation)];
        if (same != null && used.add(same.id)) local = same;
      }
      if (local == null) {
        out.add(
          IncomingItem(
            x,
            IncomingKind.added,
            sectionName: names[x.sectionId]!,
            newSection: !sectionMap.containsKey(x.sectionId),
          ),
        );
        continue;
      }
      if (local.deletedAt != null) {
        out.add(
          IncomingItem(
            x,
            IncomingKind.trashed,
            local: local,
            sectionName: names[x.sectionId]!,
            newSection: !sectionMap.containsKey(x.sectionId),
          ),
        );
        continue;
      }
      final changes = await _changes(x, local, sectionMap[x.sectionId]);
      final kind = x.priceCents != local.priceCents
          ? IncomingKind.price
          : changes.isEmpty
          ? IncomingKind.same
          : IncomingKind.other;
      final changed = dates[local.id] ?? local.createdAt;
      out.add(
        IncomingItem(
          x,
          kind,
          local: local,
          sectionName: names[x.sectionId]!,
          newSection: !sectionMap.containsKey(x.sectionId),
          changes: changes,
          localIsNewer:
              kind != IncomingKind.same && changed.isAfter(x.changedAt),
        ),
      );
    }
    return out;
  }

  /// Guarda los productos elegidos. O se guardan todos o ninguno.
  /// Lo que este celular tiene de más (stock, ventas, costos) no se toca.
  Future<void> applyTransfer(
    TransferFile file,
    List<IncomingItem> items, {
    required String filePath,
    required String photosDir,
  }) async {
    _checkAllowed();
    final written = await TransferFile.extractPhotos(
      filePath,
      names: {for (final i in items) ...i.incoming.photos},
      photosDir: photosDir,
    );
    try {
      await transaction(() async {
        final sectionIds = await _ensureSections(file.sections, {
          for (final i in items) i.incoming.sectionId,
        });
        for (final i in items) {
          await _saveIncoming(
            i,
            sectionIds[i.incoming.sectionId]!,
            photosDir: photosDir,
          );
        }
      });
    } catch (_) {
      for (final name in written) {
        File('$photosDir/$name').deleteSync();
      }
      rethrow;
    }
  }

  Future<void> _saveIncoming(
    IncomingItem item,
    String sectionId, {
    required String photosDir,
  }) async {
    final x = item.incoming;
    final id = item.local?.id ?? x.id;
    final current = await _photoPaths(id);
    final incoming = [
      for (final n in x.photos)
        if (File('$photosDir/$n').existsSync()) n,
    ];
    // Un código que aquí ya es de otro producto no se copia.
    final taken = <String>{};
    Future<String?> code(String? c) async {
      if (c == null || c.trim().isEmpty || !taken.add(c.trim())) return null;
      final owner = (await findByAnyBarcode(c))?.product;
      return owner == null || owner.id == id ? c : null;
    }

    await saveProduct(
      ProductDraft(
        id: id,
        sectionId: sectionId,
        name: x.name,
        brand: x.brand,
        presentation: x.presentation,
        barcode: await code(x.barcode),
        priceCents: x.priceCents,
        saleUnit: x.saleUnit,
        minStock: x.minStock,
        location: x.location,
        // Sin fotos en el archivo, se quedan las de este celular.
        photoPaths: incoming.isEmpty ? current : incoming,
        packages: [
          for (final pk in x.packages)
            PackageDraft(
              name: pk.name,
              units: pk.units,
              priceCents: pk.priceCents,
              barcode: await code(pk.barcode),
            ),
        ],
        tiers: x.tiers,
      ),
    );
    if (item.kind == IncomingKind.trashed) await restoreProduct(id);

    final existing = {
      for (final f in await (select(
        photoFingerprints,
      )..where((f) => f.productId.equals(id))).get())
        '${f.photoPath}|${f.histogram}|${f.ocrText}',
    };
    for (final f in x.prints) {
      final photo = incoming.contains(f.photo) ? f.photo : null;
      if (!existing.add('$photo|${f.histogram}|${f.text}')) continue;
      await addFingerprint(
        productId: id,
        photoPath: photo,
        histogram: f.histogram,
        ocrText: f.text,
        shape: f.shape,
      );
    }
  }

  Future<List<String>> _photoPaths(String productId) async => [
    for (final x
        in await (select(productPhotos)
              ..where(
                (x) => x.productId.equals(productId) & x.deletedAt.isNull(),
              )
              ..orderBy([(x) => OrderingTerm.asc(x.sortOrder)]))
            .get())
      x.localPath,
  ];

  /// Sección de este celular para cada una del archivo: por id o, si se
  /// crearon por separado, por nombre.
  Future<Map<String, String>> _matchSections(List<TransferSection> list) async {
    final active = await allSections();
    return {
      for (final s in list)
        s.id:
            ?(active.where((a) => a.id == s.id).firstOrNull ??
                    active
                        .where((a) => normalize(a.name) == normalize(s.name))
                        .firstOrNull)
                ?.id,
    };
  }

  Future<Map<String, String>> _ensureSections(
    List<TransferSection> list,
    Set<String> neededIds,
  ) async {
    final map = {...await _matchSections(list)};
    for (final s in list) {
      if (map.containsKey(s.id) || !neededIds.contains(s.id)) continue;
      final trashed = await sectionById(s.id);
      if (trashed != null) {
        await restoreSection(s.id);
      } else {
        await saveSection(
          newSectionId: s.id,
          name: s.name,
          icon: s.icon,
          color: s.color,
        );
      }
      map[s.id] = s.id;
    }
    return map;
  }

  /// Qué tiene distinto el producto del archivo, sin contar el precio.
  Future<List<String>> _changes(
    TransferProduct x,
    Product p,
    String? sectionId,
  ) async {
    final d = (await watchProductDetail(p.id).first)!;
    final photos = [for (final f in d.photos) f.localPath].join('|');
    String pack(Iterable<(String, double, int)> l) =>
        (l.map((e) => '$e').toList()..sort()).join();
    return [
      if (x.name != p.name) 'nombre',
      if ((x.brand ?? '') != (p.brand ?? '')) 'marca',
      if ((x.presentation ?? '') != (p.presentation ?? '')) 'tamaño',
      if (sectionId != p.sectionId) 'sección',
      if (x.saleUnit != p.saleUnit) 'venta por unidad o kilo',
      if (x.photos.isNotEmpty && x.photos.join('|') != photos) 'foto',
      if (pack(x.packages.map((k) => (k.name, k.units, k.priceCents))) !=
          pack(d.packages.map((k) => (k.name, k.units, k.priceCents))))
        'caja o paquete',
      if (pack(x.tiers.map((t) => ('', t.minQty, t.unitPriceCents))) !=
          pack(d.tiers.map((t) => ('', t.minQty, t.unitPriceCents))))
        'precio por mayor',
      if ((x.location ?? '') != (p.location ?? '')) 'ubicación',
      if (x.minStock != p.minStock) 'aviso de stock',
    ];
  }

  /// "Coca-Cola 2 L" y "coca-cola 2L" son el mismo producto.
  String _key(String name, String? brand, String? size) =>
      '${familyKey(name, brand)}|${normalize(size ?? '').replaceAll(' ', '')}';
}
