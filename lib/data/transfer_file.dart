import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'db/database.dart';

/// Archivo para pasar productos de un celular a otro sin internet: un .zip
/// con `productos.json` y, si se quiere, la carpeta `fotos/`.
/// No lleva stock, ventas, proveedores ni costos: eso es de cada celular.
class TransferFile {
  TransferFile({
    required this.createdAt,
    required this.author,
    required this.withPhotos,
    required this.sections,
    required this.products,
  });
  final DateTime createdAt;
  final String author;
  final bool withPhotos;
  final List<TransferSection> sections;
  final List<TransferProduct> products;

  static const _app = 'sistema_pos_tienda';
  static const _version = 1;
  static const _maxJson = 60 * 1024 * 1024;
  static const _maxPhoto = 15 * 1024 * 1024;

  Map<String, dynamic> toJson() => {
    'app': _app,
    'version': _version,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'author': author,
    'withPhotos': withPhotos,
    'sections': [for (final s in sections) s.toJson()],
    'products': [for (final x in products) x.toJson()],
  };

  /// Deja que la pantalla se dibuje entre un paso y otro. No se usa un
  /// Isolate: son pocos datos, y en modo depuración puede quedar en pausa para
  /// siempre si se desconecta el cable.
  static Future<void> _breathe() => Future<void>.delayed(Duration.zero);

  /// Escribe el archivo en [path], de a una foto para no trabar la pantalla.
  Future<void> write(String path, {required String photosDir}) async {
    final json = jsonEncode(toJson());
    final photos = {
      if (withPhotos)
        for (final x in products) ...x.photos,
    };
    final zip = ZipFileEncoder()..create(path);
    try {
      final bytes = utf8.encode(json);
      zip.addArchiveFile(ArchiveFile('productos.json', bytes.length, bytes));
      for (final name in photos) {
        await _breathe();
        final f = File(p.join(photosDir, name));
        // Las fotos ya vienen comprimidas: se guardan tal cual.
        if (f.existsSync()) {
          zip.addFileSync(f, 'fotos/$name', ZipFileEncoder.store);
        }
      }
    } finally {
      zip.closeSync();
    }
  }

  /// Lee el archivo sin guardar nada. Si no sirve, lanza
  /// [DbValidationException] con un mensaje claro.
  static Future<TransferFile> read(String path) async {
    await _breathe();
    return _readSync(path);
  }

  static TransferFile _readSync(String path) {
    final Map<String, dynamic> json;
    try {
      final input = InputFileStream(path);
      try {
        final entry = ZipDecoder().decodeStream(input).find('productos.json');
        if (entry == null || entry.size > _maxJson) {
          throw const FormatException();
        }
        json =
            jsonDecode(utf8.decode(entry.readBytes()!)) as Map<String, dynamic>;
      } finally {
        input.closeSync();
      }
      if (json['app'] != _app) throw const FormatException();
    } catch (_) {
      throw DbValidationException(
        'Ese archivo no es de esta app o llegó incompleto. '
        'Pida que se lo envíen otra vez.',
      );
    }
    if (json['version'] is int && json['version'] as int > _version) {
      throw DbValidationException(
        'El archivo se hizo con una versión más nueva de la app. '
        'Actualice la app en este celular.',
      );
    }
    try {
      final sections = [
        for (final s in json['sections'] as List)
          TransferSection.fromJson(s as Map<String, dynamic>),
      ];
      final ids = {for (final s in sections) s.id};
      final products = [
        for (final x in json['products'] as List)
          TransferProduct.fromJson(x as Map<String, dynamic>),
      ];
      if (products.any((x) => !ids.contains(x.sectionId))) {
        throw const FormatException();
      }
      return TransferFile(
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          json['createdAt'] as int,
        ),
        author: json['author'] as String,
        withPhotos: json['withPhotos'] as bool,
        sections: sections,
        products: products,
      );
    } catch (_) {
      throw DbValidationException(
        'El archivo tiene datos dañados. No se guardó nada.',
      );
    }
  }

  /// Saca del archivo las fotos [names] hacia [photosDir]. Nunca reemplaza
  /// una que ya exista. Devuelve las que escribió.
  static Future<List<String>> extractPhotos(
    String path, {
    required Set<String> names,
    required String photosDir,
  }) async {
    final written = <String>[];
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      for (final name in names) {
        await _breathe();
        final target = File(p.join(photosDir, name));
        if (target.existsSync()) continue;
        final entry = archive.find('fotos/$name');
        if (entry == null || entry.size > _maxPhoto) continue;
        final Uint8List? bytes = entry.readBytes();
        if (bytes == null || bytes.isEmpty) continue;
        target.writeAsBytesSync(bytes);
        written.add(name);
      }
    } finally {
      input.closeSync();
    }
    return written;
  }
}

class TransferSection {
  TransferSection({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
  });
  final String id;
  final String name;
  final String icon;
  final int color;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'color': color,
  };

  factory TransferSection.fromJson(Map<String, dynamic> j) => TransferSection(
    id: _text(j['id'], 60),
    name: _text(j['name'], 60),
    icon: _text(j['icon'], 30),
    color: j['color'] as int,
  );
}

/// Lo que identifica un producto por foto; va aunque no se envíen las fotos.
typedef TransferPrint = ({
  String? photo,
  String histogram,
  String text,
  String shape,
});

class TransferProduct {
  TransferProduct({
    required this.id,
    required this.sectionId,
    required this.name,
    this.brand,
    this.presentation,
    this.barcode,
    required this.priceCents,
    required this.saleUnit,
    this.minStock,
    this.location,
    required this.changedAt,
    this.photos = const [],
    this.packages = const [],
    this.tiers = const [],
    this.prints = const [],
  });
  final String id;
  final String sectionId;
  final String name;
  final String? brand;
  final String? presentation;
  final String? barcode;
  final int priceCents;
  final SaleUnit saleUnit;
  final double? minStock;
  final String? location;

  /// Última vez que se cambió la ficha (no el stock).
  final DateTime changedAt;
  final List<String> photos;
  final List<PackageDraft> packages;
  final List<({double minQty, int unitPriceCents})> tiers;
  final List<TransferPrint> prints;

  String get fullName => productFullName(name, presentation);

  Map<String, dynamic> toJson() => {
    'id': id,
    'sectionId': sectionId,
    'name': name,
    'brand': ?brand,
    'presentation': ?presentation,
    'barcode': ?barcode,
    'priceCents': priceCents,
    'saleUnit': saleUnit.name,
    'minStock': ?minStock,
    'location': ?location,
    'changedAt': changedAt.millisecondsSinceEpoch,
    'photos': photos,
    'packages': [
      for (final x in packages)
        {
          'name': x.name,
          'units': x.units,
          'priceCents': x.priceCents,
          'barcode': ?x.barcode,
        },
    ],
    'tiers': [
      for (final t in tiers)
        {'minQty': t.minQty, 'unitPriceCents': t.unitPriceCents},
    ],
    'prints': [
      for (final f in prints)
        {
          'photo': ?f.photo,
          'histogram': f.histogram,
          'text': f.text,
          'shape': f.shape,
        },
    ],
  };

  factory TransferProduct.fromJson(Map<String, dynamic> j) => TransferProduct(
    id: _text(j['id'], 60),
    sectionId: _text(j['sectionId'], 60),
    name: _text(j['name'], 120),
    brand: j['brand'] as String?,
    presentation: j['presentation'] as String?,
    barcode: j['barcode'] as String?,
    priceCents: _positive(j['priceCents']),
    saleUnit: SaleUnit.values.byName(j['saleUnit'] as String),
    minStock: (j['minStock'] as num?)?.toDouble(),
    location: j['location'] as String?,
    changedAt: DateTime.fromMillisecondsSinceEpoch(j['changedAt'] as int),
    photos: [for (final n in j['photos'] as List) _photoName(n)],
    packages: [
      for (final x in j['packages'] as List)
        PackageDraft(
          name: _text(x['name'], 60),
          units: (x['units'] as num).toDouble(),
          priceCents: _positive(x['priceCents']),
          barcode: x['barcode'] as String?,
        ),
    ],
    tiers: [
      for (final t in j['tiers'] as List)
        (
          minQty: (t['minQty'] as num).toDouble(),
          unitPriceCents: _positive(t['unitPriceCents']),
        ),
    ],
    prints: [
      for (final f in j['prints'] as List)
        (
          photo: f['photo'] == null ? null : _photoName(f['photo']),
          histogram: f['histogram'] as String,
          text: f['text'] as String,
          // Los archivos de antes no lo traen.
          shape: f['shape'] as String? ?? '',
        ),
    ],
  );
}

String _text(Object? v, int max) {
  final s = (v as String).trim();
  if (s.isEmpty || s.length > max) throw const FormatException();
  return s;
}

int _positive(Object? v) => (v as int) > 0 ? v : throw const FormatException();

/// Solo nombres simples: un archivo armado a mano no puede escribir fuera de
/// la carpeta de fotos ("../../algo").
String _photoName(Object? v) {
  final s = v as String;
  if (!isPhotoName(s)) throw const FormatException();
  return s;
}

bool isPhotoName(String s) =>
    RegExp(r'^[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp)$').hasMatch(s);
