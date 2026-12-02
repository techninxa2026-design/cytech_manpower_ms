import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/cytech_theme.dart';
import '../core/inventory_models.dart';
import '../core/manpower_api.dart';
import '../core/production_app_store.dart';

class InventoryItemEditor extends StatefulWidget {
  const InventoryItemEditor({super.key, required this.store, this.item});
  final ProductionAppStore store;
  final InventoryItem? item;

  @override
  State<InventoryItemEditor> createState() => _InventoryItemEditorState();
}

class _InventoryItemEditorState extends State<InventoryItemEditor> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  late final TextEditingController _name;
  late final TextEditingController _shopName;
  late final TextEditingController _shopAddress;
  late final TextEditingController _unitPrice;
  late final TextEditingController _openingQuantity;
  List<InventorySupplier> _suppliers = [];
  String? _selectedSupplierId;
  bool _loadingSuppliers = false;
  late String? _rowVersion = widget.item?.rowVersion;
  Future<List<int>>? _existingPhoto;
  Future<List<int>>? _existingBusinessCard;
  XFile? _photo;
  XFile? _businessCard;
  bool _removeBusinessCard = false;
  bool _picking = false;
  bool _saving = false;
  String? _imageError;
  String? _error;

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _name = TextEditingController(text: item?.name ?? '');
    _shopName = TextEditingController(text: item?.shopName ?? '');
    _shopAddress = TextEditingController(text: item?.shopAddress ?? '');
    _unitPrice = TextEditingController(text: item?.unitPrice ?? '');
    _openingQuantity = TextEditingController(text: '0');
    unawaited(_loadSuppliers());
    if (item != null) {
      _existingPhoto = widget.store.loadInventoryPhoto(item.id);
      if (item.businessCardUrl != null) {
        _existingBusinessCard = widget.store.loadInventoryBusinessCard(item.id);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _shopName.dispose();
    _shopAddress.dispose();
    _unitPrice.dispose();
    _openingQuantity.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    if (mounted) setState(() => _loadingSuppliers = true);
    try {
      final suppliers = await widget.store.loadInventorySuppliers(take: 500);
      if (!mounted) return;
      final itemSupplierId = widget.item?.supplierId;
      final match = itemSupplierId == null
          ? suppliers.where((supplier) =>
              supplier.name.toLowerCase() == _shopName.text.trim().toLowerCase() &&
              supplier.address.toLowerCase() == _shopAddress.text.trim().toLowerCase())
          : suppliers.where((supplier) => supplier.id == itemSupplierId);
      setState(() {
        _suppliers = suppliers;
        _selectedSupplierId = match.isEmpty ? null : match.first.id;
        _loadingSuppliers = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingSuppliers = false);
    }
  }

  Future<void> _pickImage({required bool businessCard}) async {
    if (_picking || _saving) return;
    setState(() { _picking = true; _imageError = null; });
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (picked == null || !mounted) return;
      final file = File(picked.path);
      if (await file.length() > 5 * 1024 * 1024) {
        setState(() => _imageError = 'Choose an image no larger than 5 MB.');
        return;
      }
      setState(() {
        if (businessCard) {
          _businessCard = picked;
          _removeBusinessCard = false;
        } else {
          _photo = picked;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _imageError = 'Unable to open the photo gallery. Try again.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    if (!_editing && _photo == null) {
      setState(() => _imageError = 'Add a product photo to continue.');
      return;
    }
    setState(() { _saving = true; _error = null; _imageError = null; });
    try {
      if (_editing) {
        await widget.store.updateInventoryItem(
          item: widget.item!,
          rowVersion: _rowVersion ?? widget.item!.rowVersion,
          name: _name.text,
          shopName: _shopName.text,
          shopAddress: _shopAddress.text,
          unitPrice: _unitPrice.text,
          supplierId: _selectedSupplierId,
          photoPath: _photo?.path,
          businessCardPath: _businessCard?.path,
          removeBusinessCard: _removeBusinessCard,
          // The version is advanced after a concurrency conflict while the
          // entered values stay visible for review.
        );
      } else {
        await widget.store.createInventoryItem(
          name: _name.text,
          shopName: _shopName.text,
          shopAddress: _shopAddress.text,
          unitPrice: _unitPrice.text,
          supplierId: _selectedSupplierId,
          initialQuantity: int.parse(_openingQuantity.text),
          photoPath: _photo!.path,
          businessCardPath: _businessCard?.path,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      var message = _message(error);
      if (_editing && error is ManpowerApiException && error.status == 409) {
        try {
          final latest = await widget.store.loadInventoryItem(widget.item!.id);
          _rowVersion = latest.rowVersion;
          message = 'Another administrator updated this product. The latest version '
              'was loaded; review your changes and save again.';
        } catch (_) {
          message = 'This product changed on the server. Refresh inventory and reopen it.';
        }
      } else if (error is! ManpowerApiException || error.status >= 500 || error.status == 0) {
        message = _editing
            ? 'Could not save product details. Check your connection and retry.'
            : 'The save could not be confirmed. Refresh the inventory list before trying again.';
      }
      setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _message(Object error) {
    if (error is ManpowerApiException) return error.message;
    if (error is StateError) return error.message;
    return 'The product could not be saved. Check your connection and try again.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(_editing ? 'Edit product' : 'Add product'),
          backgroundColor: cyCanvas,
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(17),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [cyNavy, cyNavyLight]),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Row(children: [
                    CircleAvatar(
                      backgroundColor: Color(0xFF23425C),
                      child: Icon(Icons.inventory_2_outlined, color: cyOrange),
                    ),
                    SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('COMPANY INVENTORY', style: TextStyle(
                            color: cyOrange, fontSize: 9, letterSpacing: 1.3,
                            fontWeight: FontWeight.w900)),
                        SizedBox(height: 4),
                        Text('Keep product and supplier details together.',
                            style: TextStyle(color: Colors.white, fontSize: 12,
                                height: 1.35, fontWeight: FontWeight.w700)),
                      ],
                    )),
                  ]),
                ),
                const SectionTitle('Product details'),
                TextFormField(
                  controller: _name,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 160,
                  decoration: const InputDecoration(
                    labelText: 'Product name',
                    hintText: 'e.g. Network switch',
                    prefixIcon: Icon(Icons.inventory_2_outlined),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 2
                      ? 'Enter a product name (at least 2 characters).' : null,
                ),
                if (!_editing) ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _openingQuantity,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Opening quantity',
                      prefixIcon: Icon(Icons.numbers_rounded),
                    ),
                    validator: (value) {
                      final quantity = int.tryParse(value ?? '');
                      if (quantity == null || quantity < 0 || quantity > 1000000) {
                        return 'Enter a quantity from 0 to 1,000,000.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 6),
                  const InfoBanner(
                    'This records the starting stock. Use Receive stock for later additions.',
                    icon: Icons.info_outline_rounded,
                    color: cyNavy,
                  ),
                ],
                TextFormField(
                  controller: _unitPrice,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(
                    RegExp(r'^\d{0,16}(?:\.\d{0,2})?'))],
                  decoration: const InputDecoration(
                    labelText: 'Unit purchase price (BDT)',
                    hintText: '0.00',
                    prefixIcon: Icon(Icons.payments_outlined),
                    helperText: 'Price for one unit. Enter up to two decimal places.',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return 'Enter the unit purchase price.';
                    final amount = num.tryParse(text);
                    if (amount == null || amount < 0 ||
                        !RegExp(r'^\d{1,16}(?:\.\d{1,2})?$').hasMatch(text)) {
                      return 'Enter a valid non-negative BDT price with up to 2 decimals.';
                    }
                    return null;
                  },
                ),
                const SectionTitle('Supplier'),
                if (_loadingSuppliers)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_suppliers.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    value: _selectedSupplierId ?? '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Use a saved supplier',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Enter a new supplier'),
                      ),
                      for (final supplier in _suppliers)
                        DropdownMenuItem(
                          value: supplier.id,
                          child: Text(supplier.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _saving ? null : (id) {
                      InventorySupplier? supplier;
                      for (final item in _suppliers) {
                        if (item.id == id) {
                          supplier = item;
                          break;
                        }
                      }
                      setState(() {
                        _selectedSupplierId = supplier?.id;
                        if (supplier != null) {
                          _shopName.text = supplier.name;
                          _shopAddress.text = supplier.address;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                TextFormField(
                  controller: _shopName,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 160,
                  onChanged: (_) {
                    if (_selectedSupplierId != null) {
                      setState(() => _selectedSupplierId = null);
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Supplier or shop name',
                    hintText: 'Where the product was sourced',
                    prefixIcon: Icon(Icons.storefront_outlined),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 2
                      ? 'Enter the supplier name.' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _shopAddress,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) {
                    if (_selectedSupplierId != null) {
                      setState(() => _selectedSupplierId = null);
                    }
                  },
                  minLines: 2,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Supplier address',
                    hintText: 'Enter the location or full address',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 3
                      ? 'Enter the supplier address.' : null,
                ),
                const SectionTitle('Product photo'),
                _PhotoSelector(
                  title: 'Product photo',
                  subtitle: _editing
                      ? 'Current photo stays unless you replace it.'
                      : 'Required · JPG, PNG or WEBP · up to 5 MB',
                  selected: _photo,
                  existing: _existingPhoto,
                  canRemove: false,
                  busy: _picking || _saving,
                  onChoose: () => _pickImage(businessCard: false),
                  onRemove: null,
                ),
                const SectionTitle('Shop business card',
                    action: 'OPTIONAL'),
                _PhotoSelector(
                  title: 'Business card image',
                  subtitle: _businessCard != null
                      ? 'New image selected.'
                      : _removeBusinessCard
                          ? 'The saved business card will be removed.'
                          : _editing && widget.item!.businessCardUrl != null
                              ? 'Current card saved securely.'
                              : 'Add a photo if you have the shop’s card.',
                  selected: _businessCard,
                  existing: _removeBusinessCard ? null : _existingBusinessCard,
                  canRemove: _businessCard != null ||
                      (_editing && widget.item!.businessCardUrl != null && !_removeBusinessCard),
                  busy: _picking || _saving,
                  onChoose: () => _pickImage(businessCard: true),
                  onRemove: () => setState(() {
                    if (_businessCard != null) {
                      _businessCard = null;
                    } else {
                      _removeBusinessCard = true;
                    }
                  }),
                ),
                if (_imageError != null) ...[
                  const SizedBox(height: 8),
                  InfoBanner(_imageError!, color: const Color(0xFF9C3C2E)),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(_error!, color: const Color(0xFF9C3C2E)),
                ],
              ],
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 13),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving || _picking ? null : _save,
                icon: _saving
                    ? const SizedBox.square(dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2,
                            color: Colors.white))
                    : const Icon(Icons.check_rounded),
                label: Text(_saving
                    ? 'SAVING…'
                    : _editing ? 'SAVE PRODUCT DETAILS' : 'ADD TO INVENTORY'),
              ),
            ),
          ),
        ),
      );
}

class _PhotoSelector extends StatelessWidget {
  const _PhotoSelector({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.existing,
    required this.canRemove,
    required this.busy,
    required this.onChoose,
    required this.onRemove,
  });

  final String title;
  final String subtitle;
  final XFile? selected;
  final Future<List<int>>? existing;
  final bool canRemove;
  final bool busy;
  final VoidCallback onChoose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => CyCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 74,
              height: 74,
              child: selected != null
                  ? Image.file(File(selected!.path), fit: BoxFit.cover)
                  : existing != null
                      ? FutureBuilder<List<int>>(
                          future: existing,
                          builder: (context, snapshot) => snapshot.hasData
                              ? Image.memory(Uint8List.fromList(snapshot.data!),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _fallback())
                              : _fallback(),
                        )
                      : _fallback(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: cyNavy,
                  fontWeight: FontWeight.w900, fontSize: 12)),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(color: cyMuted,
                  fontSize: 10, height: 1.35)),
              const SizedBox(height: 7),
              Wrap(spacing: 3, children: [
                TextButton.icon(
                  onPressed: busy ? null : onChoose,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(selected == null && existing == null
                      ? Icons.add_photo_alternate_outlined : Icons.refresh_rounded,
                      size: 15),
                  label: Text(busy ? 'Please wait' : 'Choose photo'),
                ),
                if (canRemove && onRemove != null)
                  TextButton(
                    onPressed: busy ? null : onRemove,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF9C3C2E),
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Remove'),
                  ),
              ]),
            ],
          )),
        ]),
      );

  Widget _fallback() => Container(
        color: const Color(0xFFEAF0F4),
        alignment: Alignment.center,
        child: Icon(existing == null
            ? Icons.add_photo_alternate_outlined : Icons.image_outlined,
            color: const Color(0xFF8797A5), size: 27),
      );
}
