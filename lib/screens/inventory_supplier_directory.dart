import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/cytech_theme.dart';
import '../core/inventory_models.dart';
import '../core/manpower_api.dart';
import '../core/production_app_store.dart';
import 'inventory_item_editor.dart';

class InventorySupplierDirectoryPage extends StatefulWidget {
  const InventorySupplierDirectoryPage({
    super.key,
    required this.store,
    required this.onInventoryChanged,
  });

  final ProductionAppStore store;
  final VoidCallback onInventoryChanged;

  @override
  State<InventorySupplierDirectoryPage> createState() =>
      _InventorySupplierDirectoryPageState();
}

class _InventorySupplierDirectoryPageState
    extends State<InventorySupplierDirectoryPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<InventorySupplier> _suppliers = [];
  String _stockFilter = 'all';
  String? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _load() async {
    final request = ++_request;
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final rows = await widget.store.loadInventorySuppliers(
        query: _search.text,
        stockFilter: _stockFilter,
        take: 500,
      );
      if (!mounted || request != _request) return;
      setState(() { _suppliers = rows; _loading = false; });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() { _error = _message(error); _loading = false; });
    }
  }

  String _message(Object error) {
    if (error is ManpowerApiException || error is StateError) return error.toString();
    return 'Suppliers could not be loaded. Check your connection and retry.';
  }

  Future<void> _createSupplier() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierProfileDialog(store: widget.store),
    );
    if (saved == true) {
      _search.clear();
      _stockFilter = 'all';
      widget.onInventoryChanged();
      await _load();
    }
  }

  Future<void> _openSupplier(InventorySupplier supplier) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InventorySupplierDetailsPage(
        store: widget.store,
        supplierId: supplier.id,
        onInventoryChanged: () {
          widget.onInventoryChanged();
          unawaited(_load());
        },
      ),
    ));
    if (changed == true) {
      widget.onInventoryChanged();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.store.isAdmin) {
      return const Center(child: Text('Administrator access required.'));
    }
    final units = _suppliers.fold<int>(0, (sum, row) => sum + row.unitsOnHand);
    final products = _suppliers.fold<int>(0, (sum, row) => sum + row.activeProductCount);
    final value = _suppliers.fold<double>(
      0,
      (sum, row) => sum + (double.tryParse(row.estimatedStockValue) ?? 0),
    );

    return Scaffold(
      backgroundColor: cyCanvas,
      appBar: AppBar(
        title: const Text('Supplier directory'),
        backgroundColor: cyCanvas,
        actions: [
          IconButton(
            tooltip: 'Add supplier',
            onPressed: _createSupplier,
            icon: const Icon(Icons.add_business_outlined),
          ),
          const SizedBox(width: 5),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            _SupplierHero(
              supplierCount: _suppliers.length,
              productCount: products,
              units: units,
              value: value,
              onAdd: _createSupplier,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _search,
              onChanged: _searchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search supplier, address, product, price or quantity',
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _search.clear();
                          _load();
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 7,
              runSpacing: 3,
              children: [
                _StockFilterChip(label: 'All', value: 'all', selected: _stockFilter,
                    onSelected: _setStockFilter),
                _StockFilterChip(label: 'Has stock', value: 'in-stock', selected: _stockFilter,
                    onSelected: _setStockFilter),
                _StockFilterChip(label: 'Out of stock', value: 'out-of-stock', selected: _stockFilter,
                    onSelected: _setStockFilter),
                _StockFilterChip(label: 'Archived', value: 'archived', selected: _stockFilter,
                    onSelected: _setStockFilter),
                _StockFilterChip(label: 'No active products', value: 'no-active-products', selected: _stockFilter,
                    onSelected: _setStockFilter),
              ],
            ),
            const SizedBox(height: 15),
            Row(children: [
              const Expanded(child: Text('SUPPLIERS', style: _supplierEyebrow)),
              Text(_loading ? 'Updating…' : '${_suppliers.length} found',
                  style: const TextStyle(color: cyMuted, fontSize: 10,
                      fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 8),
            if (_error != null)
              _DirectoryState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load suppliers',
                message: _error!,
                actionLabel: 'Retry',
                onAction: _load,
              )
            else if (_loading && _suppliers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_suppliers.isEmpty)
              _DirectoryState(
                icon: Icons.storefront_outlined,
                title: _search.text.trim().isEmpty ? 'No suppliers yet' : 'No matches found',
                message: _search.text.trim().isEmpty
                    ? 'Create a supplier profile or add one while registering a product.'
                    : 'Try another name, address, product, price or stock filter.',
                actionLabel: _search.text.trim().isEmpty ? 'Add supplier' : 'Clear search',
                onAction: _search.text.trim().isEmpty
                    ? _createSupplier
                    : () { _search.clear(); _stockFilter = 'all'; _load(); },
              )
            else
              for (final supplier in _suppliers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _SupplierCard(
                    supplier: supplier,
                    onTap: () => _openSupplier(supplier),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  void _setStockFilter(String value) {
    if (value == _stockFilter) return;
    setState(() => _stockFilter = value);
    _load();
  }
}

class InventorySupplierDetailsPage extends StatefulWidget {
  const InventorySupplierDetailsPage({
    super.key,
    required this.store,
    required this.supplierId,
    required this.onInventoryChanged,
  });

  final ProductionAppStore store;
  final String supplierId;
  final VoidCallback onInventoryChanged;

  @override
  State<InventorySupplierDetailsPage> createState() =>
      _InventorySupplierDetailsPageState();
}

class _InventorySupplierDetailsPageState
    extends State<InventorySupplierDetailsPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  InventorySupplierDetail? _detail;
  String _filter = 'active';
  String? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _load() async {
    final request = ++_request;
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final detail = await widget.store.loadInventorySupplier(
        id: widget.supplierId,
        query: _search.text,
        productFilter: _filter,
      );
      if (!mounted || request != _request) return;
      setState(() { _detail = detail; _loading = false; });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() { _error = error is ManpowerApiException || error is StateError
          ? error.toString()
          : 'Supplier details could not be loaded. Retry when you are online.';
        _loading = false;
      });
    }
  }

  Future<void> _editSupplier() async {
    final supplier = _detail?.supplier;
    if (supplier == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierProfileDialog(store: widget.store, supplier: supplier),
    );
    if (saved == true) {
      widget.onInventoryChanged();
      await _load();
    }
  }

  Future<void> _deleteSupplier() async {
    final supplier = _detail?.supplier;
    if (supplier == null || supplier.productCount != 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this supplier?'),
        content: const Text('This supplier has no linked products. Its profile will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep supplier')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB93825)),
              child: const Text('Delete supplier')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.store.deleteInventorySupplier(supplier.id);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      _toast(error is ManpowerApiException || error is StateError
          ? error.toString() : 'Supplier could not be deleted. Refresh and retry.');
    }
  }

  Future<void> _editProduct(InventoryItem item) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InventoryItemEditor(store: widget.store, item: item),
    ));
    if (saved == true) {
      widget.onInventoryChanged();
      await _load();
    }
  }

  Future<void> _viewBusinessCard(InventoryItem item) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('SUPPLIER BUSINESS CARD', style: _supplierEyebrow),
            const SizedBox(height: 8),
            Text(item.shopName, style: const TextStyle(color: cyNavy,
                fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(height: 210, width: double.infinity,
                child: _SupplierPrivateImage(
                  store: widget.store, itemId: item.id, businessCard: true,
                  cacheKey: item.rowVersion,
                  size: (MediaQuery.sizeOf(context).width - 96).clamp(180.0, 420.0).toDouble(),
                  height: 210,
                  fit: BoxFit.contain,
                )),
            ),
            Align(alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context),
                child: const Text('Close'))),
          ]),
        ),
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final supplier = _detail?.supplier;
    return Scaffold(
      backgroundColor: cyCanvas,
      appBar: AppBar(
        title: Text(supplier?.name ?? 'Supplier details', maxLines: 1,
            overflow: TextOverflow.ellipsis),
        backgroundColor: cyCanvas,
        actions: [
          IconButton(tooltip: 'Edit supplier', onPressed: supplier == null ? null : _editSupplier,
              icon: const Icon(Icons.edit_outlined)),
          if (supplier?.productCount == 0)
            IconButton(tooltip: 'Delete unused supplier', onPressed: _deleteSupplier,
                icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              sliver: SliverList(delegate: SliverChildListDelegate([
                if (supplier != null) _SupplierDetailHero(supplier: supplier),
                const SizedBox(height: 15),
                TextField(
                  controller: _search,
                  onChanged: _searchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Search products, price or quantity',
                    suffixIcon: _search.text.isEmpty ? null : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () { _search.clear(); _load(); },
                      icon: const Icon(Icons.close_rounded),
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 9),
                Wrap(spacing: 7, runSpacing: 3, children: [
                  _StockFilterChip(label: 'Active', value: 'active', selected: _filter,
                      onSelected: _setFilter),
                  _StockFilterChip(label: 'In stock', value: 'in-stock', selected: _filter,
                      onSelected: _setFilter),
                  _StockFilterChip(label: 'Out of stock', value: 'out-of-stock', selected: _filter,
                      onSelected: _setFilter),
                  _StockFilterChip(label: 'Archived', value: 'archived', selected: _filter,
                      onSelected: _setFilter),
                  _StockFilterChip(label: 'All products', value: 'all', selected: _filter,
                      onSelected: _setFilter),
                ]),
                const SizedBox(height: 13),
                Row(children: [
                  const Expanded(child: Text('LINKED PRODUCTS', style: _supplierEyebrow)),
                  Text(_loading ? 'Updating…' : '${_detail?.items.length ?? 0} shown',
                      style: const TextStyle(color: cyMuted, fontSize: 10,
                          fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 8),
                if (_error != null)
                  _DirectoryState(icon: Icons.cloud_off_outlined,
                    title: 'Could not load products', message: _error!,
                    actionLabel: 'Retry', onAction: _load)
                else if (_loading && _detail == null)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 46),
                    child: Center(child: CircularProgressIndicator()))
                else if (_detail?.items.isEmpty ?? true)
                  const _DirectoryState(
                    icon: Icons.inventory_2_outlined,
                    title: 'No products match',
                    message: 'Try another stock filter or search term.',
                  ),
              ])),
            ),
            if (_error == null && _detail != null && _detail!.items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                sliver: SliverList(delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = _detail!.items[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: _SupplierProductCard(
                        store: widget.store,
                        item: item,
                        onEdit: () => _editProduct(item),
                        onViewCard: item.businessCardUrl == null
                            ? null : () => _viewBusinessCard(item),
                      ),
                    );
                  },
                  childCount: _detail!.items.length,
                )),
              ),
          ],
        ),
      ),
    );
  }

  void _setFilter(String value) {
    if (value == _filter) return;
    setState(() => _filter = value);
    _load();
  }

}

class _SupplierHero extends StatelessWidget {
  const _SupplierHero({required this.supplierCount, required this.productCount,
    required this.units, required this.value, required this.onAdd});
  final int supplierCount, productCount, units;
  final double value;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [cyNavy, cyNavyLight],
          begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [BoxShadow(color: Color(0x21071A2E), blurRadius: 18,
          offset: Offset(0, 8))],
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('SUPPLIER MANAGEMENT', style: _supplierEyebrow),
      const SizedBox(height: 5),
      const Text('Every source, in one place.', style: TextStyle(color: Colors.white,
          fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -.5)),
      const SizedBox(height: 13),
      Row(children: [
        _SupplierMetric(value: '$supplierCount', label: 'SUPPLIERS'),
        _SupplierMetric(value: '$productCount', label: 'ACTIVE PRODUCTS'),
        _SupplierMetric(value: '$units', label: 'UNITS'),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFFB5C6D5), size: 17),
        const SizedBox(width: 7),
        Expanded(child: Text('Estimated stock value · ${formatInventoryBdt(value)}',
            style: const TextStyle(color: Colors.white, fontSize: 11,
                fontWeight: FontWeight.w800))),
        TextButton.icon(onPressed: onAdd,
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          icon: const Icon(Icons.add_rounded, size: 17), label: const Text('Add')),
      ]),
    ]),
  );
}

class _SupplierMetric extends StatelessWidget {
  const _SupplierMetric({required this.value, required this.label});
  final String value, label;
  @override
  Widget build(BuildContext context) => Expanded(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: const TextStyle(color: Colors.white, fontSize: 20,
          fontWeight: FontWeight.w900)),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFB5C6D5), fontSize: 8,
              letterSpacing: .5, fontWeight: FontWeight.w800)),
    ],
  ));
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({required this.supplier, required this.onTap});
  final InventorySupplier supplier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CyCard(
    padding: EdgeInsets.zero,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Row(children: [
          Container(width: 48, height: 48,
            decoration: BoxDecoration(color: cyOrangeSoft,
                borderRadius: BorderRadius.circular(15)),
            alignment: Alignment.center,
            child: Text(supplier.name.isEmpty ? 'S' : supplier.name[0].toUpperCase(),
              style: const TextStyle(color: cyOrange, fontSize: 19,
                  fontWeight: FontWeight.w900))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Text(supplier.name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: cyNavy, fontSize: 14,
                  fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(supplier.address, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: cyMuted, fontSize: 10, height: 1.35)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              _SupplierTag('${supplier.activeProductCount} active products'),
              _SupplierTag('${supplier.unitsOnHand} units'),
              if (supplier.unpricedProductCount > 0)
                _SupplierTag('${supplier.unpricedProductCount} unpriced'),
            ]),
          ])),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Icon(Icons.arrow_forward_rounded, color: cyOrange, size: 19),
            const SizedBox(height: 9),
            Text(formatInventoryBdt(supplier.estimatedStockValue), textAlign: TextAlign.end,
              style: const TextStyle(color: cyNavy, fontSize: 10,
                  fontWeight: FontWeight.w900)),
          ]),
        ]),
      ),
    ),
  );
}

class _SupplierTag extends StatelessWidget {
  const _SupplierTag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xFFF0F4F7),
        borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: const TextStyle(color: cyNavy, fontSize: 9,
        fontWeight: FontWeight.w800)),
  );
}

class _SupplierDetailHero extends StatelessWidget {
  const _SupplierDetailHero({required this.supplier});
  final InventorySupplier supplier;
  @override
  Widget build(BuildContext context) => CyCard(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 52, height: 52,
          decoration: BoxDecoration(color: cyOrangeSoft,
              borderRadius: BorderRadius.circular(16)),
          alignment: Alignment.center,
          child: Text(supplier.name.isEmpty ? 'S' : supplier.name[0].toUpperCase(),
            style: const TextStyle(color: cyOrange, fontSize: 20,
                fontWeight: FontWeight.w900))),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          const Text('SUPPLIER PROFILE', style: _supplierEyebrow),
          const SizedBox(height: 4),
          Text(supplier.name, style: const TextStyle(color: cyNavy,
              fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(supplier.address, style: const TextStyle(color: cyMuted,
              fontSize: 11, height: 1.35)),
        ])),
      ]),
      const Divider(height: 24),
      Wrap(spacing: 16, runSpacing: 8, children: [
        _DetailStat('${supplier.productCount}', 'TOTAL PRODUCTS'),
        _DetailStat('${supplier.unitsOnHand}', 'UNITS AVAILABLE'),
        _DetailStat(formatInventoryBdt(supplier.estimatedStockValue), 'ESTIMATED VALUE'),
        if (supplier.unpricedProductCount > 0)
          _DetailStat('${supplier.unpricedProductCount}', 'UNPRICED'),
      ]),
    ]),
  );
}

class _DetailStat extends StatelessWidget {
  const _DetailStat(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => SizedBox(width: 135, child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: const TextStyle(color: cyNavy, fontSize: 13,
          fontWeight: FontWeight.w900)),
      Text(label, style: const TextStyle(color: cyMuted, fontSize: 8,
          letterSpacing: .5, fontWeight: FontWeight.w800)),
    ],
  ));
}

class _SupplierProductCard extends StatelessWidget {
  const _SupplierProductCard({required this.store, required this.item,
    required this.onEdit, required this.onViewCard});
  final ProductionAppStore store;
  final InventoryItem item;
  final VoidCallback onEdit;
  final VoidCallback? onViewCard;

  @override
  Widget build(BuildContext context) => CyCard(
    padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(borderRadius: BorderRadius.circular(12),
          child: _SupplierPrivateImage(store: store, itemId: item.id,
              cacheKey: item.rowVersion, size: 76)),
        const SizedBox(width: 11),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: cyNavy, fontSize: 14,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(item.shopAddress, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: cyMuted, fontSize: 10, height: 1.3)),
          const SizedBox(height: 7),
          StatusPill(item.isArchived ? 'ARCHIVED' : item.quantityOnHand == 0
              ? 'OUT OF STOCK' : '${item.quantityOnHand} ON HAND',
            tint: item.isArchived ? const Color(0xFF637182) :
              item.quantityOnHand == 0 ? const Color(0xFFB93825) : cyNavy,
            background: item.isArchived ? const Color(0xFFF0F2F4) :
              item.quantityOnHand == 0 ? const Color(0xFFFFEDEA) : const Color(0xFFEAF1F6),
            icon: item.isArchived ? Icons.inventory_2_outlined :
              item.quantityOnHand == 0 ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded),
        ])),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        const Icon(Icons.payments_outlined, size: 15, color: cyMuted),
        const SizedBox(width: 5),
        const Text('Unit price', style: TextStyle(color: cyMuted, fontSize: 10,
            fontWeight: FontWeight.w700)),
        const Spacer(),
        Text(formatInventoryBdt(item.unitPrice), style: const TextStyle(
            color: cyNavy, fontSize: 11, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 16),
          label: const Text('Edit product'),
        )),
        if (onViewCard != null) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'View supplier business card',
            onPressed: onViewCard,
            style: IconButton.styleFrom(
                foregroundColor: cyNavy, side: const BorderSide(color: Color(0xFFD6E0E8))),
            icon: const Icon(Icons.contact_page_outlined),
          ),
        ],
      ]),
    ]),
  );
}

class _SupplierPrivateImage extends StatefulWidget {
  const _SupplierPrivateImage({required this.store, required this.itemId,
    this.businessCard = false, this.cacheKey = '', this.size = 80, this.height,
    this.fit = BoxFit.cover});
  final ProductionAppStore store;
  final String itemId;
  final bool businessCard;
  final String cacheKey;
  final double size;
  final double? height;
  final BoxFit fit;
  @override
  State<_SupplierPrivateImage> createState() => _SupplierPrivateImageState();
}

class _SupplierPrivateImageState extends State<_SupplierPrivateImage> {
  late Future<List<int>> _image;
  @override
  void initState() { super.initState(); _start(); }
  void _start() => _image = widget.businessCard
      ? widget.store.loadInventoryBusinessCard(widget.itemId)
      : widget.store.loadInventoryPhoto(widget.itemId);
  @override
  void didUpdateWidget(covariant _SupplierPrivateImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId || oldWidget.businessCard != widget.businessCard ||
        oldWidget.cacheKey != widget.cacheKey) _start();
  }
  @override
  Widget build(BuildContext context) => SizedBox(width: widget.size, height: widget.height ?? widget.size,
    child: FutureBuilder<List<int>>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data!.isNotEmpty) {
          return Image.memory(Uint8List.fromList(snapshot.data!), fit: widget.fit,
              errorBuilder: (_, __, ___) => _fallback());
        }
        if (snapshot.hasError) return _fallback();
        return Container(color: const Color(0xFFEAF0F4),
            alignment: Alignment.center,
            child: const SizedBox.square(dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2)));
      },
    ));
  Widget _fallback() => Container(color: const Color(0xFFEAF0F4),
      alignment: Alignment.center,
      child: Icon(widget.businessCard ? Icons.contact_page_outlined : Icons.inventory_2_outlined,
          color: const Color(0xFF8797A5), size: 25));
}

class _SupplierProfileDialog extends StatefulWidget {
  const _SupplierProfileDialog({required this.store, this.supplier});
  final ProductionAppStore store;
  final InventorySupplier? supplier;
  @override
  State<_SupplierProfileDialog> createState() => _SupplierProfileDialogState();
}

class _SupplierProfileDialogState extends State<_SupplierProfileDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  bool _saving = false;
  String? _error;
  bool get _editing => widget.supplier != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.supplier?.name ?? '');
    _address = TextEditingController(text: widget.supplier?.address ?? '');
  }
  @override
  void dispose() { _name.dispose(); _address.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() { _saving = true; _error = null; });
    try {
      if (_editing) {
        await widget.store.updateInventorySupplier(
            supplier: widget.supplier!, name: _name.text, address: _address.text);
      } else {
        await widget.store.createInventorySupplier(name: _name.text, address: _address.text);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is ManpowerApiException || error is StateError
          ? error.toString() : 'Supplier profile could not be saved. Retry.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_editing ? 'Edit supplier' : 'Add supplier'),
    content: Form(key: _formKey, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
      TextFormField(controller: _name, enabled: !_saving,
        textCapitalization: TextCapitalization.words, maxLength: 160,
        decoration: const InputDecoration(labelText: 'Supplier name',
            prefixIcon: Icon(Icons.storefront_outlined)),
        validator: (value) => (value?.trim().length ?? 0) < 2
            ? 'Enter a supplier name.' : null),
      const SizedBox(height: 8),
      TextFormField(controller: _address, enabled: !_saving,
        textCapitalization: TextCapitalization.sentences, minLines: 2, maxLines: 4,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Supplier address',
            alignLabelWithHint: true, prefixIcon: Icon(Icons.location_on_outlined)),
        validator: (value) => (value?.trim().length ?? 0) < 3
            ? 'Enter a supplier address.' : null),
      if (_error != null) ...[
        const SizedBox(height: 8),
        InfoBanner(_error!, color: const Color(0xFF9C3C2E)),
      ],
    ]))),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel')),
      FilledButton.icon(onPressed: _saving ? null : _save,
          icon: _saving ? const SizedBox.square(dimension: 15,
              child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check_rounded),
          label: Text(_saving ? 'Saving…' : _editing ? 'Save changes' : 'Create supplier')),
    ],
  );
}

class _StockFilterChip extends StatelessWidget {
  const _StockFilterChip({required this.label, required this.value,
    required this.selected, required this.onSelected});
  final String label, value, selected;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label), selected: selected == value,
    onSelected: (_) => onSelected(value),
  );
}

class _DirectoryState extends StatelessWidget {
  const _DirectoryState({required this.icon, required this.title,
    required this.message, this.actionLabel, this.onAction});
  final IconData icon;
  final String title, message;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => CyCard(child: Column(
    children: [
      Icon(icon, color: cyOrange, size: 30),
      const SizedBox(height: 8),
      Text(title, textAlign: TextAlign.center, style: const TextStyle(
          color: cyNavy, fontWeight: FontWeight.w900, fontSize: 14)),
      const SizedBox(height: 5),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(
          color: cyMuted, fontSize: 11, height: 1.4)),
      if (actionLabel != null && onAction != null) ...[
        const SizedBox(height: 11),
        OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    ],
  ));
}

const _supplierEyebrow = TextStyle(color: cyOrange, fontSize: 9,
    letterSpacing: 1.2, fontWeight: FontWeight.w900);
