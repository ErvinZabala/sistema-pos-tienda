import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../core/features.dart';
import '../core/money.dart';
import '../core/text_utils.dart';
import '../data/db/database.dart';
import '../data/photo_storage.dart';
import '../data/product_recognizer.dart';
import '../data/providers.dart';
import 'photo_preview_screen.dart';
import 'widgets/date_field.dart';
import 'widgets/product_widgets.dart';
import 'widgets/section_style.dart';

const _maxPhotos = 3;

/// Formulario para crear o editar un producto.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    super.key,
    this.productId,
    this.initialSectionId,
    this.initialBarcode,
    this.initialPhoto,
    this.likeProductId,
    this.initialName,
    this.missedId,
  });
  final String? productId;
  final String? initialSectionId;
  final String? initialBarcode;

  /// Foto ya sacada al buscar el producto (ruta relativa).
  final String? initialPhoto;

  /// Nombre que alguien buscó y no estaba.
  final String? initialName;

  /// Aviso de "no lo encontré" que se cierra al guardar.
  final String? missedId;

  /// "Agregar otro tamaño": copia nombre, marca y sección de este producto.
  final String? likeProductId;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _PackageRow {
  _PackageRow({
    String name = '',
    String units = '',
    String price = '',
    String barcode = '',
  }) : name = TextEditingController(text: name),
       units = TextEditingController(text: units),
       price = TextEditingController(text: price),
       barcode = TextEditingController(text: barcode);
  final TextEditingController name, units, price, barcode;
  void dispose() {
    name.dispose();
    units.dispose();
    price.dispose();
    barcode.dispose();
  }
}

class _TierRow {
  _TierRow({String minQty = '', String price = ''})
    : minQty = TextEditingController(text: minQty),
      price = TextEditingController(text: price);
  final TextEditingController minQty, price;
  void dispose() {
    minQty.dispose();
    price.dispose();
  }
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _presentation = TextEditingController();
  final _price = TextEditingController();
  final _barcode = TextEditingController();
  final _stock = TextEditingController();
  DateTime? _expiry;
  final _minStock = TextEditingController();
  final _location = TextEditingController();
  final _photos = <String>[];
  final _packages = <_PackageRow>[];
  final _tiers = <_TierRow>[];
  List<Section> _sections = [];
  String? _sectionId;
  SaleUnit _saleUnit = SaleUnit.unit;
  bool _loading = true;
  bool _saving = false;
  bool _showMore = false;

  bool get _editing => widget.productId != null;

  /// Producto del que se copian datos (el mismo que se edita, u otro tamaño).
  String? get _sourceId => widget.productId ?? widget.likeProductId;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    // Si las secciones y el producto ya están en memoria (casi siempre:
    // se vienen de la pantalla anterior), el formulario se arma YA, antes
    // del primer cuadro. Así la transición desliza el formulario completo
    // en vez de una pantalla vacía que luego "salta".
    final cachedSections = ref.read(sectionsProvider).value;
    final cachedDetail = _sourceId != null
        ? ref.read(productDetailProvider(_sourceId!)).value
        : null;
    if (cachedSections != null && (_sourceId == null || cachedDetail != null)) {
      _fill(cachedSections.map((s) => s.section).toList(), cachedDetail);
    } else {
      _loadAsync();
    }
  }

  Future<void> _loadAsync() async {
    final db = ref.read(dbProvider);
    final sections = await db.allSections();
    final detail = _sourceId != null
        ? await db.watchProductDetail(_sourceId!).first
        : null;
    if (mounted) setState(() => _fill(sections, detail));
  }

  void _fill(List<Section> sections, ProductDetail? d) {
    _sections = sections;
    _sectionId = widget.initialSectionId;
    _barcode.text = widget.initialBarcode ?? '';
    _name.text = widget.initialName ?? '';
    if (widget.initialPhoto != null) _photos.add(widget.initialPhoto!);
    if (!_editing && d != null) {
      final p = d.product;
      _name.text = p.name;
      _brand.text = p.brand ?? '';
      _location.text = p.location ?? '';
      _sectionId = p.sectionId;
      _saleUnit = p.saleUnit;
    }
    if (_editing) {
      if (d != null) {
        final p = d.product;
        _name.text = p.name;
        _brand.text = p.brand ?? '';
        _presentation.text = p.presentation ?? '';
        _price.text = centsToInput(p.priceCents);
        _barcode.text = p.barcode ?? '';
        _minStock.text = p.minStock == null ? '' : formatQty(p.minStock!);
        _location.text = p.location ?? '';
        _sectionId = p.sectionId;
        _saleUnit = p.saleUnit;
        _photos.addAll(d.photos.map((x) => x.localPath));
        _packages.addAll(
          d.packages.map(
            (x) => _PackageRow(
              name: x.name,
              units: formatQty(x.units),
              price: centsToInput(x.priceCents),
              barcode: x.barcode ?? '',
            ),
          ),
        );
        _tiers.addAll(
          d.tiers.map(
            (x) => _TierRow(
              minQty: formatQty(x.minQty),
              price: centsToInput(x.unitPriceCents),
            ),
          ),
        );
        _showMore =
            p.brand != null ||
            p.minStock != null ||
            p.location != null ||
            _packages.isNotEmpty ||
            _tiers.isNotEmpty;
      }
    }
    if (_sectionId == null && _sections.isNotEmpty) {
      _sectionId = _sections.first.id;
    }
    _loading = false;
  }

  @override
  void dispose() {
    // La foto que vino de la búsqueda y no se usó: no dejarla ocupando lugar.
    final photo = widget.initialPhoto;
    if (photo != null && !((_saved || _saving) && _photos.contains(photo))) {
      PhotoStorage.instance.resolve(photo).delete().ignore();
    }
    for (final c in [
      _name,
      _brand,
      _presentation,
      _price,
      _barcode,
      _stock,
      _minStock,
      _location,
    ]) {
      c.dispose();
    }
    for (final r in _packages) {
      r.dispose();
    }
    for (final r in _tiers) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(source: source);
      if (picked == null) return;
      final rel = await PhotoStorage.instance.importPhoto(picked.path);
      if (!mounted) return;
      // Vista previa: Original / Sin fondo. Devuelve la foto elegida.
      final chosen = await PhotoPreviewScreen.open(context, rel);
      if (chosen != null && mounted) setState(() => _photos.add(chosen));
    } catch (e) {
      if (mounted) {
        showSnack(context, 'No se pudo cargar la foto: $e', error: true);
      }
    }
  }

  Future<void> _scanBarcode(TextEditingController target) async {
    final code = await context.push<String>('/scan?mode=pick');
    if (code != null && mounted) target.text = code;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_sectionId == null) {
      showSnack(context, 'Elija una sección', error: true);
      return;
    }
    if (!_editing && !await _confirmRepeated()) return;
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final id = await ref
          .read(dbProvider)
          .saveProduct(
            ProductDraft(
              id: widget.productId,
              sectionId: _sectionId!,
              name: _name.text,
              brand: _brand.text,
              presentation: _presentation.text,
              barcode: _barcode.text,
              priceCents: parseBsToCents(_price.text)!,
              saleUnit: _saleUnit,
              stock: parseQty(_stock.text) ?? 0,
              initialExpiry: _expiry,
              minStock: parseQty(_minStock.text),
              location: _location.text,
              photoPaths: _photos,
              packages: [
                for (final r in _packages)
                  PackageDraft(
                    name: r.name.text,
                    units: parseQty(r.units.text) ?? 0,
                    priceCents: parseBsToCents(r.price.text) ?? 0,
                    barcode: r.barcode.text,
                  ),
              ],
              tiers: [
                for (final r in _tiers)
                  (
                    minQty: parseQty(r.minQty.text) ?? 0,
                    unitPriceCents: parseBsToCents(r.price.text) ?? 0,
                  ),
              ],
            ),
          );
      _saved = true;
      if (widget.missedId case final m?) {
        final photo = await ref.read(dbProvider).closeMissed(m);
        if (photo != null) PhotoStorage.instance.remove(photo);
      }
      // En segundo plano: huellas de las fotos nuevas para reconocer por foto.
      ProductRecognizer.ensureFingerprints(ref.read(dbProvider)).ignore();
      if (!mounted) return;
      showSnack(context, 'Producto guardado');
      if (_editing) {
        context.pop();
      } else {
        context.pushReplacement('/product/$id');
      }
    } on DbValidationException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Avisa si ese producto ya está registrado con el mismo tamaño: dos
  /// precios para lo mismo confunden a quien consulta.
  Future<bool> _confirmRepeated() async {
    final family = await ref
        .read(dbProvider)
        .watchFamily(_name.text, _brand.text)
        .first;
    final size = normalize(_presentation.text);
    final same = family
        .where((p) => normalize(p.presentation ?? '') == size)
        .firstOrNull;
    if (same == null || !mounted) return true;
    final keep = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ya está registrado'),
        content: Text(
          '"${same.name}${size.isEmpty ? '' : ' ${same.presentation}'}" ya existe '
          'a ${formatBs(same.priceCents)}. Si es otro tamaño, escríbalo en "Tamaño".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Guardar igual'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Corregir'),
          ),
        ],
      ),
    );
    return keep == true;
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Obligatorio' : null;

  String? _priceValidator(String? v) {
    final c = parseBsToCents(v ?? '');
    if (c == null || c <= 0) return 'Precio inválido';
    return null;
  }

  String? _optionalQty(String? v) =>
      (v == null || v.trim().isEmpty || parseQty(v) != null)
      ? null
      : 'Número inválido';

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_editing ? 'Editar producto' : 'Nuevo producto'),
        ),
        body: const DelayedLoading(),
      );
    }
    final isKg = _saleUnit == SaleUnit.kg;
    final unitLabel = isKg ? 'kg' : 'unid.';
    final decimalKb = const TextInputType.numberWithOptions(decimal: true);

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Editar producto' : 'Nuevo producto'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            // ── Fotos ──
            SizedBox(
              height: 110,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < _photos.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Stack(
                        children: [
                          PhotoThumb(_photos[i], size: 110),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () =>
                                  setState(() => _photos.removeAt(i)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_photos.length < _maxPhotos) ...[
                    _PhotoButton(
                      icon: Icons.photo_camera,
                      label: 'Tomar foto',
                      onTap: () => _addPhoto(ImageSource.camera),
                    ),
                    const SizedBox(width: 8),
                    _PhotoButton(
                      icon: Icons.photo_library,
                      label: 'Galería',
                      onTap: () => _addPhoto(ImageSource.gallery),
                    ),
                  ],
                ],
              ),
            ),
            Text(
              'Fotos opcionales (hasta $_maxPhotos)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),

            // ── Datos principales ──
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nombre *',
                hintText: 'Ej. Coca-Cola (sin el tamaño)',
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _presentation,
              decoration: const InputDecoration(
                labelText: 'Tamaño',
                hintText: 'Ej. 2 L, 500 ml, 1 kg',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _price,
              keyboardType: decimalKb,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: isKg ? 'Precio por kilo *' : 'Precio de venta *',
                prefixText: 'Bs ',
              ),
              validator: _priceValidator,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _sectionId,
              decoration: const InputDecoration(labelText: 'Sección *'),
              items: [
                for (final s in _sections)
                  DropdownMenuItem(
                    value: s.id,
                    child: Row(
                      children: [
                        SectionBadge(icon: s.icon, color: s.color, size: 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(s.name, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _sectionId = v),
              validator: (v) => v == null ? 'Elija una sección' : null,
            ),
            const SizedBox(height: 12),
            SegmentedButton<SaleUnit>(
              segments: const [
                ButtonSegment(
                  value: SaleUnit.unit,
                  icon: Icon(Icons.looks_one_outlined),
                  label: Text('Por unidad'),
                ),
                ButtonSegment(
                  value: SaleUnit.kg,
                  icon: Icon(Icons.scale_outlined),
                  label: Text('Por kilo'),
                ),
              ],
              selected: {_saleUnit},
              onSelectionChanged: (s) => setState(() => _saleUnit = s.first),
            ),
            const SizedBox(height: 12),
            if (kUseBarcodes)
              TextFormField(
                controller: _barcode,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Código de barras',
                  hintText: 'Opcional',
                  suffixIcon: IconButton(
                    tooltip: 'Escanear',
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: () => _scanBarcode(_barcode),
                  ),
                ),
              ),
            // ── Más detalles ──
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Más detalles'),
              subtitle: const Text(
                'Marca, cantidades, vencimiento, caja o paquete, precio por mayor',
              ),
              trailing: Icon(_showMore ? Icons.expand_less : Icons.expand_more),
              onTap: () => setState(() => _showMore = !_showMore),
            ),
            if (_showMore) ...[
              // Al editar, el stock se cambia desde la ficha del producto
              // (Entrada / Ajustar), para que quede anotado el motivo.
              if (!_editing) ...[
                TextFormField(
                  controller: _stock,
                  keyboardType: decimalKb,
                  decoration: InputDecoration(
                    labelText: '¿Cuánto hay ahora?',
                    hintText: 'Vacío: no llevar cantidades',
                    suffixText: unitLabel,
                  ),
                  validator: _optionalQty,
                ),
                const SizedBox(height: 12),
                ExpiryField(
                  value: _expiry,
                  onChanged: (d) => setState(() => _expiry = d),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _brand,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Marca',
                  hintText: 'Ej. PIL',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _location,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Ubicación',
                  hintText: 'Ej. Estante 2, Refrigerador',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _minStock,
                keyboardType: decimalKb,
                decoration: InputDecoration(
                  labelText: 'Avisar cuando queden',
                  suffixText: unitLabel,
                ),
                validator: _optionalQty,
              ),
              const SizedBox(height: 20),
              _SubHeader(
                title: 'Caja o paquete',
                help: 'Otra forma de vender el mismo producto. Ej. Maple = 30 huevos, Caja = 24 latas',
                onAdd: () => setState(() => _packages.add(_PackageRow())),
              ),
              for (var i = 0; i < _packages.length; i++)
                _PackageEditor(
                  row: _packages[i],
                  unitLabel: unitLabel,
                  onScan: () => _scanBarcode(_packages[i].barcode),
                  onRemove: () =>
                      setState(() => _packages.removeAt(i).dispose()),
                ),
              const SizedBox(height: 20),
              _SubHeader(
                title: 'Precio por mayor',
                help: 'Desde cierta cantidad, cada unidad cuesta menos. Ej. desde 6 → Bs 4,50 c/u',
                onAdd: () => setState(() => _tiers.add(_TierRow())),
              ),
              for (var i = 0; i < _tiers.length; i++)
                _TierEditor(
                  row: _tiers[i],
                  unitLabel: unitLabel,
                  onRemove: () => setState(() => _tiers.removeAt(i).dispose()),
                ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Guardar'),
          ),
        ),
      ),
    );
  }
}

class _PhotoButton extends StatelessWidget {
  const _PhotoButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 110,
          height: 110,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 36, color: scheme.primary),
              const SizedBox(height: 4),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader({
    required this.title,
    required this.help,
    required this.onAdd,
  });
  final String title;
  final String help;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Text(help, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add),
          label: const Text('Agregar'),
        ),
      ],
    );
  }
}

class _PackageEditor extends StatelessWidget {
  const _PackageEditor({
    required this.row,
    required this.unitLabel,
    required this.onScan,
    required this.onRemove,
  });
  final _PackageRow row;
  final VoidCallback onScan;
  final String unitLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const kb = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: TextFormField(
                  controller: row.name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre',
                    hintText: 'Caja',
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Falta' : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextFormField(
                  controller: row.units,
                  keyboardType: kb,
                  decoration: InputDecoration(
                    labelText: 'Cant.',
                    suffixText: unitLabel,
                  ),
                  validator: (v) =>
                      (parseQty(v ?? '') ?? 0) <= 0 ? 'Falta' : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextFormField(
                  controller: row.price,
                  keyboardType: kb,
                  decoration: const InputDecoration(
                    labelText: 'Precio',
                    prefixText: 'Bs ',
                  ),
                  validator: (v) =>
                      (parseBsToCents(v ?? '') ?? 0) <= 0 ? 'Falta' : null,
                ),
              ),
              IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (kUseBarcodes)
            TextFormField(
              controller: row.barcode,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Código de la caja o paquete',
                hintText: 'Opcional',
                suffixIcon: IconButton(
                  tooltip: 'Escanear',
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: onScan,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TierEditor extends StatelessWidget {
  const _TierEditor({
    required this.row,
    required this.unitLabel,
    required this.onRemove,
  });
  final _TierRow row;
  final String unitLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const kb = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextFormField(
              controller: row.minQty,
              keyboardType: kb,
              decoration: InputDecoration(
                labelText: 'Desde',
                suffixText: unitLabel,
              ),
              validator: (v) =>
                  (parseQty(v ?? '') ?? 0) <= 1 ? 'Mayor a 1' : null,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextFormField(
              controller: row.price,
              keyboardType: kb,
              decoration: const InputDecoration(
                labelText: 'Precio c/u',
                prefixText: 'Bs ',
              ),
              validator: (v) =>
                  (parseBsToCents(v ?? '') ?? 0) <= 0 ? 'Falta' : null,
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.remove_circle_outline),
          ),
        ],
      ),
    );
  }
}
