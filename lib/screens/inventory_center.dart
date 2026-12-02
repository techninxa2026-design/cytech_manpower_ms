import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/cytech_theme.dart';
import '../core/inventory_models.dart';
import '../core/manpower_api.dart';
import '../core/production_app_store.dart';
import 'inventory_item_editor.dart';
import 'inventory_supplier_directory.dart';

class InventoryCenter extends StatefulWidget {
  const InventoryCenter({super.key, required this.store});
  final ProductionAppStore store;

  @override
  State<InventoryCenter> createState() => _InventoryCenterState();
}

class _InventoryCenterState extends State<InventoryCenter> {
  final TextEditingController _search = TextEditingController();
  List<InventoryItem> _items = [];
  List<InventoryIssue> _issues = [];
  List<InventoryMovement> _movements = [];
  bool _loading = true;
  bool _archived = false;
  bool _outOfStockOnly = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet && mounted) setState(() => _loading = true);
    try {
      final values = await Future.wait<dynamic>([
        widget.store.loadInventoryItems(includeArchived: true),
        widget.store.loadOpenInventoryIssues(),
        widget.store.loadInventoryMovements(take: 8),
      ]);
      if (!mounted) return;
      setState(() {
        _items = values[0] as List<InventoryItem>;
        _issues = values[1] as List<InventoryIssue>;
        _movements = values[2] as List<InventoryMovement>;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  String _message(Object error) {
    if (error is ManpowerApiException) return error.message;
    if (error is StateError) return error.message;
    return 'Inventory could not be loaded. Check your connection and try again.';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editItem([InventoryItem? item]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InventoryItemEditor(store: widget.store, item: item),
    ));
    if (saved == true) await _load(quiet: true);
  }

  Future<void> _openSuppliers() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => InventorySupplierDirectoryPage(
        store: widget.store,
        onInventoryChanged: () => _load(quiet: true),
      ),
    ));
    if (changed == true) await _load(quiet: true);
  }

  Future<void> _changeStock(InventoryItem item, _StockAction action) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StockCommandDialog(
        item: item,
        action: action,
        onSubmit: (quantity, recipient, reason, requestId) async {
          if (action == _StockAction.receive) {
            await widget.store.receiveInventoryStock(
              itemId: item.id,
              quantity: quantity,
              reason: reason,
              requestId: requestId,
            );
          } else {
            await widget.store.issueInventoryStock(
              itemId: item.id,
              quantity: quantity,
              recipientName: recipient ?? '',
              reason: reason,
              requestId: requestId,
            );
          }
        },
      ),
    );
    if (saved == true) {
      _toast(action == _StockAction.receive ? 'Stock received.' : 'Stock issued.');
      await _load(quiet: true);
    }
  }

  Future<void> _correctIssue(InventoryIssue issue) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CorrectIssueDialog(
        issue: issue,
        onSubmit: (target, reason, requestId) =>
            widget.store.correctInventoryIssue(
          issueId: issue.issue.id,
          targetQuantity: target,
          reason: reason,
          requestId: requestId,
        ),
      ),
    );
    if (saved == true) {
      _toast('Issue quantity corrected; stock history was preserved.');
      await _load(quiet: true);
    }
  }

  Future<void> _settleIssue(InventoryIssue issue) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SettleIssueDialog(
        issue: issue,
        onSubmit: (used, returned, reason, requestId) =>
            widget.store.settleInventoryIssue(
          issueId: issue.issue.id,
          usedQuantity: used,
          returnedQuantity: returned,
          reason: reason,
          requestId: requestId,
        ),
      ),
    );
    if (saved == true) {
      _toast('Usage and returned stock recorded.');
      await _load(quiet: true);
    }
  }

  Future<void> _archiveOrDelete(InventoryItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this product?'),
        content: const Text(
          'Products with movement history are archived after stock and open '
          'issues are cleared. A never-used product with zero stock can be '
          'permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep product'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB93825)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await widget.store.deleteOrArchiveInventoryItem(item.id);
      _toast((result['message'] ?? 'Product removed.').toString());
      await _load(quiet: true);
    } catch (error) {
      _toast(_message(error));
    }
  }

  Future<void> _restore(InventoryItem item) async {
    try {
      await widget.store.restoreInventoryItem(item.id);
      _toast('Product restored to active inventory.');
      await _load(quiet: true);
    } catch (error) {
      _toast(_message(error));
    }
  }

  Future<void> _showHistory(InventoryItem item) async {
    try {
      final movements = await widget.store.loadInventoryMovements(
        itemId: item.id,
        take: 100,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: cyCanvas,
        builder: (context) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('STOCK AUDIT', style: _eyebrow),
                      const SizedBox(height: 4),
                      Text(item.name, style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: movements.isEmpty
                      ? const Center(
                          child: Text('No stock activity has been recorded yet.',
                              style: TextStyle(color: cyMuted)))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: movements.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) =>
                              _MovementCard(movement: movements[index]),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      _toast(_message(error));
    }
  }

  Future<void> _viewBusinessCard(InventoryItem item) async {
    await showDialog<void>(
      context: context,
      builder: (context) {
        final cardWidth =
            (MediaQuery.sizeOf(context).width - 112).clamp(180.0, 420.0).toDouble();
        return Dialog(
          clipBehavior: Clip.antiAlias,
          child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('SHOP BUSINESS CARD', style: _eyebrow),
            const SizedBox(height: 7),
            Text(item.shopName, style: const TextStyle(
                color: cyNavy, fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _PrivateInventoryImage(
                store: widget.store,
                itemId: item.id,
                businessCard: true,
                cacheKey: item.rowVersion,
                size: cardWidth,
                height: cardWidth * .62,
              ),
            ),
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context),
                  child: const Text('Close'))),
          ]),
        ),
        );
      },
    );
  }

  List<InventoryItem> get _visibleItems {
    final term = _search.text.trim().toLowerCase();
    return _items.where((item) {
      if (item.isArchived != _archived) return false;
      if (_outOfStockOnly && item.quantityOnHand != 0) return false;
      if (term.isNotEmpty &&
          !item.name.toLowerCase().contains(term) &&
          !item.shopName.toLowerCase().contains(term) &&
          !item.shopAddress.toLowerCase().contains(term)) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.store.isAdmin) {
      return const Center(child: Text('Administrator access required.'));
    }
    final activeItems = _items.where((item) => !item.isArchived).toList();
    final visible = _visibleItems;
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
        children: [
          _InventoryOverview(
            itemCount: activeItems.length,
            units: activeItems.fold<int>(0, (sum, item) => sum + item.quantityOnHand),
            openIssues: _issues.length,
            onAdd: () => _editItem(),
            onSuppliers: _openSuppliers,
          ),
          const SizedBox(height: 17),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search products, shops or addresses',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('Current stock'),
                selected: !_archived,
                onSelected: (_) => setState(() {
                  _archived = false;
                  _outOfStockOnly = false;
                }),
              ),
              ChoiceChip(
                label: const Text('Out of stock'),
                selected: !_archived && _outOfStockOnly,
                onSelected: (_) => setState(() {
                  _archived = false;
                  _outOfStockOnly = !_outOfStockOnly;
                }),
              ),
              ChoiceChip(
                label: const Text('Archived'),
                selected: _archived,
                onSelected: (_) => setState(() {
                  _archived = true;
                  _outOfStockOnly = false;
                }),
              ),
            ],
          ),
          if (!_archived && _issues.isNotEmpty) ...[
            SectionTitle('Pending stock reconciliation', action: '${_issues.length} OPEN'),
            for (final issue in _issues)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _IssueCard(
                  issue: issue,
                  onCorrect: () => _correctIssue(issue),
                  onSettle: () => _settleIssue(issue),
                ),
              ),
          ],
          SectionTitle(
            _archived ? 'Archived products' : 'Company stock',
            action: '${visible.length} ITEMS',
          ),
          if (_loading && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 50),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null && _items.isEmpty)
            _LoadFailure(message: _error!, onRetry: () => _load())
          else if (visible.isEmpty)
            EmptyPanel(
              title: _archived ? 'No archived products' : 'No products found',
              message: _archived
                  ? 'Archived products will remain here with their stock history.'
                  : 'Add the equipment kept by your company to start tracking stock.',
              icon: Icons.inventory_2_outlined,
            )
          else
            for (final item in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _InventoryItemCard(
                  key: ValueKey('inventory_${item.id}'),
                  item: item,
                  store: widget.store,
                  onEdit: () => _editItem(item),
                  onReceive: () => _changeStock(item, _StockAction.receive),
                  onIssue: () => _changeStock(item, _StockAction.issue),
                  onHistory: () => _showHistory(item),
                  onBusinessCard: () => _viewBusinessCard(item),
                  onRemove: () => _archiveOrDelete(item),
                  onRestore: () => _restore(item),
                ),
              ),
          if (_error != null && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InfoBanner(_error!, color: const Color(0xFF9A4D13)),
            ),
          if (!_archived && _movements.isNotEmpty) ...[
            const SectionTitle('Recent stock activity'),
            for (final movement in _movements)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _MovementCard(movement: movement, compact: true),
              ),
          ],
        ],
      ),
    );
  }
}

const TextStyle _eyebrow = TextStyle(
  color: cyOrange,
  fontSize: 9,
  letterSpacing: 1.45,
  fontWeight: FontWeight.w900,
);

class _InventoryOverview extends StatelessWidget {
  const _InventoryOverview({
    required this.itemCount,
    required this.units,
    required this.openIssues,
    required this.onAdd,
    required this.onSuppliers,
  });

  final int itemCount;
  final int units;
  final int openIssues;
  final VoidCallback onAdd;
  final VoidCallback onSuppliers;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [cyNavy, cyNavyLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(color: Color(0x21071A2E), blurRadius: 18, offset: Offset(0, 8)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('COMPANY EQUIPMENT', style: _eyebrow),
            const SizedBox(height: 5),
            const Text('Know what is on hand.',
                style: TextStyle(color: Colors.white, fontSize: 20,
                    fontWeight: FontWeight.w900, letterSpacing: -.5)),
            const SizedBox(height: 14),
            Row(children: [
              _InventoryMetric(value: '$itemCount', label: 'PRODUCTS'),
              _InventoryMetric(value: '$units', label: 'UNITS ON HAND'),
              _InventoryMetric(value: '$openIssues', label: 'TO RECONCILE'),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: FilledButton.icon(
                onPressed: onAdd,
                style: FilledButton.styleFrom(
                  backgroundColor: cyOrange,
                  foregroundColor: Colors.white,
                  alignment: Alignment.center,
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add product'),
              )),
              const SizedBox(width: 9),
              Expanded(child: OutlinedButton.icon(
                onPressed: onSuppliers,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF8196A8)),
                  alignment: Alignment.center,
                ),
                icon: const Icon(Icons.storefront_outlined, size: 18),
                label: const Text('Suppliers'),
              )),
            ]),
          ],
        ),
      );
}

class _InventoryMetric extends StatelessWidget {
  const _InventoryMetric({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(color: Colors.white,
              fontSize: 21, fontWeight: FontWeight.w900)),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFB5C6D5),
                  fontSize: 8, letterSpacing: .7, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _InventoryItemCard extends StatelessWidget {
  const _InventoryItemCard({
    super.key,
    required this.item,
    required this.store,
    required this.onEdit,
    required this.onReceive,
    required this.onIssue,
    required this.onHistory,
    required this.onBusinessCard,
    required this.onRemove,
    required this.onRestore,
  });

  final InventoryItem item;
  final ProductionAppStore store;
  final VoidCallback onEdit;
  final VoidCallback onReceive;
  final VoidCallback onIssue;
  final VoidCallback onHistory;
  final VoidCallback onBusinessCard;
  final VoidCallback onRemove;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) => CyCard(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: _PrivateInventoryImage(
                store: store,
                itemId: item.id,
                cacheKey: item.rowVersion,
                size: 76,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(item.name, maxLines: 2,
                    overflow: TextOverflow.ellipsis, style: const TextStyle(
                      color: cyNavy, fontSize: 15, fontWeight: FontWeight.w900))),
                  PopupMenuButton<String>(
                    tooltip: 'Product actions',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 180),
                    onSelected: (value) {
                      switch (value) {
                        case 'edit':
                          onEdit();
                          break;
                        case 'history':
                          onHistory();
                          break;
                        case 'remove':
                          onRemove();
                          break;
                        case 'restore':
                          onRestore();
                          break;
                      }
                    },
                    itemBuilder: (_) => [
                      if (!item.isArchived)
                        const PopupMenuItem(value: 'edit', child: _MenuLabel(
                          icon: Icons.edit_outlined, text: 'Edit details')),
                      const PopupMenuItem(value: 'history', child: _MenuLabel(
                        icon: Icons.receipt_long_outlined, text: 'Stock history')),
                      if (!item.isArchived)
                        const PopupMenuItem(value: 'remove', child: _MenuLabel(
                          icon: Icons.archive_outlined, text: 'Archive or delete')),
                      if (item.isArchived)
                        const PopupMenuItem(value: 'restore', child: _MenuLabel(
                          icon: Icons.unarchive_outlined, text: 'Restore product')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(8, 0, 0, 5),
                      child: Icon(Icons.more_horiz_rounded, color: cyMuted),
                    ),
                  ),
                ]),
                const SizedBox(height: 3),
                Text(item.shopName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: cyInk, fontSize: 11,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(item.shopAddress, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: cyMuted, fontSize: 10, height: 1.35)),
              ])),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            StatusPill(
              item.isArchived ? 'ARCHIVED' : '${item.quantityOnHand} ON HAND',
              tint: item.isArchived
                  ? const Color(0xFF637182)
                  : item.quantityOnHand == 0 ? const Color(0xFFB93825) : cyNavy,
              background: item.isArchived
                  ? const Color(0xFFF0F2F4)
                  : item.quantityOnHand == 0
                      ? const Color(0xFFFFEDEA) : const Color(0xFFEAF1F6),
              icon: item.isArchived
                  ? Icons.inventory_2_outlined
                  : item.quantityOnHand == 0
                      ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
            ),
            const Spacer(),
            if (item.businessCardUrl != null)
              TextButton.icon(
                onPressed: onBusinessCard,
                icon: const Icon(Icons.contact_page_outlined, size: 15),
                label: const Text('View shop card'),
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF235C79),
                    padding: const EdgeInsets.symmetric(horizontal: 5)),
              ),
          ]),
          const SizedBox(height: 7),
          Row(children: [
            const Icon(Icons.payments_outlined, size: 15, color: cyMuted),
            const SizedBox(width: 5),
            const Text('Unit price', style: TextStyle(
                color: cyMuted, fontSize: 10, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(formatInventoryBdt(item.unitPrice), style: const TextStyle(
                color: cyNavy, fontSize: 11, fontWeight: FontWeight.w900)),
          ]),
          if (!item.isArchived) ...[
            const SizedBox(height: 11),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: onReceive,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Receive stock'),
              )),
              const SizedBox(width: 8),
              Expanded(child: FilledButton.icon(
                onPressed: item.quantityOnHand > 0 ? onIssue : null,
                icon: const Icon(Icons.outbox_outlined, size: 17),
                label: const Text('Issue stock'),
              )),
            ]),
          ] else ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: onRestore,
              icon: const Icon(Icons.unarchive_outlined, size: 17),
              label: const Text('Restore product'),
            )),
          ],
        ]),
      );
}

class _PrivateInventoryImage extends StatefulWidget {
  const _PrivateInventoryImage({
    required this.store,
    required this.itemId,
    this.businessCard = false,
    this.cacheKey = '',
    this.size = 100,
    this.height,
  });
  final ProductionAppStore store;
  final String itemId;
  final bool businessCard;
  final String cacheKey;
  final double size;
  final double? height;

  @override
  State<_PrivateInventoryImage> createState() => _PrivateInventoryImageState();
}

class _PrivateInventoryImageState extends State<_PrivateInventoryImage> {
  late Future<List<int>> _image;

  Future<List<int>> _load() => widget.businessCard
      ? widget.store.loadInventoryBusinessCard(widget.itemId)
      : widget.store.loadInventoryPhoto(widget.itemId);

  @override
  void initState() {
    super.initState();
    _image = _load();
  }

  @override
  void didUpdateWidget(covariant _PrivateInventoryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId ||
        oldWidget.businessCard != widget.businessCard ||
        oldWidget.cacheKey != widget.cacheKey) _image = _load();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.height ?? widget.size,
        child: FutureBuilder<List<int>>(
          future: _image,
          builder: (context, snapshot) {
            if (snapshot.hasData && snapshot.data!.isNotEmpty) {
              return Image.memory(
                Uint8List.fromList(snapshot.data!),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _fallback(),
              );
            }
            if (snapshot.hasError) return _fallback();
            return Container(
              color: const Color(0xFFEAF0F4),
              alignment: Alignment.center,
              child: const SizedBox.square(
                dimension: 19,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
        ),
      );

  Widget _fallback() => Container(
        color: const Color(0xFFEAF0F4),
        alignment: Alignment.center,
        child: Icon(
          widget.businessCard ? Icons.contact_page_outlined : Icons.inventory_2_outlined,
          size: widget.size * .36,
          color: const Color(0xFF8B9AA8),
        ),
      );
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.issue, required this.onCorrect, required this.onSettle});
  final InventoryIssue issue;
  final VoidCallback onCorrect;
  final VoidCallback onSettle;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF9F3),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFF4D8C7)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.assignment_return_outlined, color: cyOrange, size: 19),
            const SizedBox(width: 8),
            Expanded(child: Text(issue.item.name, maxLines: 1,
                overflow: TextOverflow.ellipsis, style: const TextStyle(
                    color: cyNavy, fontWeight: FontWeight.w900, fontSize: 13))),
            StatusPill('${issue.remainingQuantity} TO ACCOUNT',
                tint: const Color(0xFF9A4D13), background: const Color(0xFFFFE9D9)),
          ]),
          const SizedBox(height: 6),
          Text(
            '${issue.effectiveQuantity} issued to ${issue.issue.recipientName ?? 'recipient'}'
            ' · ${issue.usedQuantity} used · ${issue.returnedQuantity} returned',
            style: const TextStyle(color: cyMuted, fontSize: 10, height: 1.4),
          ),
          if (issue.issue.reason?.isNotEmpty == true) ...[
            const SizedBox(height: 3),
            Text(issue.issue.reason!, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: cyInk, fontSize: 10)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(
              onPressed: onCorrect,
              child: const Text('Correct quantity'),
            )),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(
              onPressed: onSettle,
              child: const Text('Record use / return'),
            )),
          ]),
        ]),
      );
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({required this.movement, this.compact = false});
  final InventoryMovement movement;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tint = switch (movement.type) {
      'receipt' || 'opening' => const Color(0xFF16875A),
      'issue' => const Color(0xFFB45A17),
      'correction' => const Color(0xFF5948A9),
      'settlement' => const Color(0xFF247C83),
      _ => cyNavy,
    };
    final detail = switch (movement.type) {
      'opening' => 'Opening balance',
      'receipt' => 'Stock received',
      'issue' => 'Issued to ${movement.recipientName ?? 'recipient'}',
      'correction' => 'Issue quantity corrected',
      'settlement' => '${movement.usedQuantity ?? 0} used · ${movement.returnedQuantity ?? 0} returned',
      _ => movement.type,
    };
    final delta = movement.stockDelta > 0
        ? '+${movement.stockDelta}'
        : movement.stockDelta.toString();
    return CyCard(
      padding: EdgeInsets.all(compact ? 11 : 13),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 35,
          height: 35,
          decoration: BoxDecoration(
              color: tint.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(11)),
          child: Icon(Icons.swap_horiz_rounded, color: tint, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(movement.itemName ?? detail, maxLines: 1,
                overflow: TextOverflow.ellipsis, style: const TextStyle(
                    color: cyNavy, fontSize: 11, fontWeight: FontWeight.w900)),
            Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: cyMuted, fontSize: 10)),
            if (movement.reason?.isNotEmpty == true)
              Text(movement.reason!, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: cyMuted, fontSize: 9)),
            Text('${movement.actorName} · ${_formatDate(movement.createdAtUtc)}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: cyMuted, fontSize: 9)),
          ])),
        const SizedBox(width: 7),
        Text(delta, style: TextStyle(color: tint, fontSize: 14,
            fontWeight: FontWeight.w900)),
      ]),
    );
  }
}

String _formatDate(DateTime? value) {
  if (value == null) return 'Time unavailable';
  final local = value.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final meridiem = local.hour < 12 ? 'AM' : 'PM';
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year} · '
      '$hour:$minute $meridiem';
}

class _LoadFailure extends StatelessWidget {
  const _LoadFailure({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => CyCard(
        child: Column(children: [
          const Icon(Icons.cloud_off_outlined, size: 31, color: cyOrange),
          const SizedBox(height: 9),
          const Text('Inventory unavailable', style: TextStyle(
              fontSize: 15, fontWeight: FontWeight.w900, color: cyNavy)),
          const SizedBox(height: 5),
          Text(message, textAlign: TextAlign.center,
              style: const TextStyle(color: cyMuted, fontSize: 11, height: 1.4)),
          const SizedBox(height: 11),
          OutlinedButton.icon(onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
        ]),
      );
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 18, color: cyNavy),
        const SizedBox(width: 10),
        Text(text),
      ]);
}

enum _StockAction { receive, issue }

class _StockCommandDialog extends StatefulWidget {
  const _StockCommandDialog({
    required this.item,
    required this.action,
    required this.onSubmit,
  });
  final InventoryItem item;
  final _StockAction action;
  final Future<void> Function(
      int quantity, String? recipient, String? reason, String requestId) onSubmit;

  @override
  State<_StockCommandDialog> createState() => _StockCommandDialogState();
}

class _StockCommandDialogState extends State<_StockCommandDialog> {
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _recipient = TextEditingController();
  final _reason = TextEditingController();
  String? _requestId;
  String? _error;
  bool _busy = false;
  bool _retrySameRequest = false;

  bool get _isReceive => widget.action == _StockAction.receive;

  @override
  void dispose() {
    _quantity.dispose();
    _recipient.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _changed() {
    if (_retrySameRequest) return;
    _requestId = null;
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final quantity = int.parse(_quantity.text.trim());
    final id = _requestId ??= newInventoryRequestId();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onSubmit(
        quantity,
        _isReceive ? null : _recipient.text.trim(),
        _reason.text.trim(),
        id,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ManpowerApiException || error is StateError
            ? error.toString()
            : 'Could not save this stock change. Check the connection and retry.';
        // A retry must repeat the same body with the same key. Do not let a
        // timeout create a second ledger movement under a different request ID.
        _retrySameRequest = error is! ManpowerApiException ||
            (error.status != 400 && error.status != 404 && error.status != 409);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_retrySameRequest && !_busy,
        child: AlertDialog(
          title: Text(_isReceive ? 'Receive stock' : 'Issue stock'),
          content: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.item.name, style: const TextStyle(
                    color: cyMuted, fontSize: 11, fontWeight: FontWeight.w700)),
                if (!_isReceive) ...[
                  const SizedBox(height: 4),
                  Text('Available: ${widget.item.quantityOnHand}',
                      style: const TextStyle(color: cyNavy, fontWeight: FontWeight.w800)),
                ],
                const SizedBox(height: 14),
                TextFormField(
                  controller: _quantity,
                  enabled: !_busy && !_retrySameRequest,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _changed(),
                  decoration: InputDecoration(
                      labelText: _isReceive ? 'Quantity received' : 'Quantity issued'),
                  validator: (value) {
                    final quantity = int.tryParse(value ?? '');
                    if (quantity == null || quantity < 1 || quantity > 1000000) {
                      return 'Enter a quantity from 1 to 1,000,000.';
                    }
                    if (!_isReceive && quantity > widget.item.quantityOnHand) {
                      return 'Only ${widget.item.quantityOnHand} unit(s) are available.';
                    }
                    return null;
                  },
                ),
                if (!_isReceive) ...[
                  const SizedBox(height: 11),
                  TextFormField(
                    controller: _recipient,
                    enabled: !_busy && !_retrySameRequest,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => _changed(),
                    maxLength: 160,
                    decoration: const InputDecoration(labelText: 'Issued to'),
                    validator: (value) => (value?.trim().length ?? 0) < 2
                        ? 'Enter the recipient name.' : null,
                  ),
                ],
                const SizedBox(height: 5),
                TextFormField(
                  controller: _reason,
                  enabled: !_busy && !_retrySameRequest,
                  onChanged: (_) => _changed(),
                  maxLength: 500,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Reason (optional)', alignLabelWithHint: true),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  InfoBanner(_error!, color: const Color(0xFF9C3C2E)),
                ],
                if (_retrySameRequest) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Retry sends the same request safely. Its original request ID is retained.',
                    style: TextStyle(color: cyMuted, fontSize: 10, height: 1.4),
                  ),
                ],
              ]),
            ),
          ),
          actions: [
            if (_retrySameRequest)
              TextButton(
                onPressed: _busy ? null : _confirmClose,
                child: const Text('Close and check history'),
              )
            else
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2,
                          color: Colors.white))
                  : Text(_retrySameRequest ? 'Retry safely' : _isReceive
                      ? 'Receive stock' : 'Issue stock'),
            ),
          ],
        ),
      );

  Future<void> _confirmClose() async {
    final close = await _confirmPendingRequestClose(context);
    if (close && mounted) Navigator.pop(context, false);
  }
}

class _CorrectIssueDialog extends StatefulWidget {
  const _CorrectIssueDialog({required this.issue, required this.onSubmit});
  final InventoryIssue issue;
  final Future<InventoryStockResult> Function(
      int target, String reason, String requestId) onSubmit;

  @override
  State<_CorrectIssueDialog> createState() => _CorrectIssueDialogState();
}

class _CorrectIssueDialogState extends State<_CorrectIssueDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quantity = TextEditingController(
      text: widget.issue.effectiveQuantity.toString());
  final _reason = TextEditingController(text: 'Corrected issue quantity');
  String? _requestId;
  String? _error;
  bool _busy = false;
  bool _retrySameRequest = false;

  @override
  void dispose() { _quantity.dispose(); _reason.dispose(); super.dispose(); }

  void _changed() {
    if (_retrySameRequest) return;
    _requestId = null;
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final target = int.parse(_quantity.text.trim());
    final id = _requestId ??= newInventoryRequestId();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onSubmit(target, _reason.text.trim(), id);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ManpowerApiException || error is StateError
            ? error.toString() : 'Could not correct the issue. Retry when connected.';
        _retrySameRequest = error is! ManpowerApiException ||
            (error.status != 400 && error.status != 404 && error.status != 409);
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final target = int.tryParse(_quantity.text) ?? widget.issue.effectiveQuantity;
    final adjustment = widget.issue.effectiveQuantity - target;
    return PopScope(
      canPop: !_retrySameRequest && !_busy,
      child: AlertDialog(
        title: const Text('Correct issued quantity'),
        content: SingleChildScrollView(child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${widget.issue.item.name} · ${widget.issue.issue.recipientName ?? 'recipient'}',
                style: const TextStyle(color: cyMuted, fontSize: 11)),
            const SizedBox(height: 4),
            Text('Currently recorded: ${widget.issue.effectiveQuantity} · '
                '${widget.issue.usedQuantity + widget.issue.returnedQuantity} already accounted',
                style: const TextStyle(color: cyNavy, fontWeight: FontWeight.w800, fontSize: 11)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _quantity,
              enabled: !_busy && !_retrySameRequest,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) { _changed(); setState(() {}); },
              decoration: const InputDecoration(labelText: 'Correct quantity to'),
              validator: (value) {
                final number = int.tryParse(value ?? '');
                if (number == null || number < 0 || number > 1000000) {
                  return 'Enter a quantity from 0 to 1,000,000.';
                }
                if (number == widget.issue.effectiveQuantity) {
                  return 'Enter a different quantity to record a correction.';
                }
                if (number < widget.issue.usedQuantity + widget.issue.returnedQuantity) {
                  return 'Cannot be less than units already accounted.';
                }
                return null;
              },
            ),
            if (adjustment != 0) ...[
              const SizedBox(height: 8),
              InfoBanner(adjustment > 0
                  ? '$adjustment unit(s) will return to available stock.'
                  : '${adjustment.abs()} additional unit(s) will be removed from stock.',
                  icon: Icons.swap_horiz_rounded, color: cyNavy),
            ],
            const SizedBox(height: 9),
            TextFormField(
              controller: _reason,
              enabled: !_busy && !_retrySameRequest,
              onChanged: (_) => _changed(),
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Why is this being corrected?'),
              validator: (value) => (value?.trim().length ?? 0) < 3
                  ? 'Enter a short correction reason.' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              InfoBanner(_error!, color: const Color(0xFF9C3C2E)),
            ],
          ]),
        )),
        actions: [
          if (_retrySameRequest)
            TextButton(
              onPressed: _busy ? null : _confirmClose,
              child: const Text('Close and check history'),
            )
          else
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox.square(dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_retrySameRequest ? 'Retry safely' : 'Save correction'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClose() async {
    final close = await _confirmPendingRequestClose(context);
    if (close && mounted) Navigator.pop(context, false);
  }
}

class _SettleIssueDialog extends StatefulWidget {
  const _SettleIssueDialog({required this.issue, required this.onSubmit});
  final InventoryIssue issue;
  final Future<InventoryStockResult> Function(
      int used, int returned, String? reason, String requestId) onSubmit;

  @override
  State<_SettleIssueDialog> createState() => _SettleIssueDialogState();
}

class _SettleIssueDialogState extends State<_SettleIssueDialog> {
  final _formKey = GlobalKey<FormState>();
  final _used = TextEditingController(text: '0');
  final _returned = TextEditingController(text: '0');
  final _reason = TextEditingController();
  String? _requestId;
  String? _error;
  bool _busy = false;
  bool _retrySameRequest = false;

  @override
  void dispose() { _used.dispose(); _returned.dispose(); _reason.dispose(); super.dispose(); }

  void _changed() {
    if (_retrySameRequest) return;
    _requestId = null;
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final used = int.parse(_used.text.trim());
    final returned = int.parse(_returned.text.trim());
    final id = _requestId ??= newInventoryRequestId();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.onSubmit(used, returned, _reason.text.trim(), id);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ManpowerApiException || error is StateError
            ? error.toString() : 'Could not record this reconciliation. Retry when connected.';
        _retrySameRequest = error is! ManpowerApiException ||
            (error.status != 400 && error.status != 404 && error.status != 409);
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final used = int.tryParse(_used.text) ?? 0;
    final returned = int.tryParse(_returned.text) ?? 0;
    final sum = used + returned;
    return PopScope(
      canPop: !_retrySameRequest && !_busy,
      child: AlertDialog(
        title: const Text('Record use and returns'),
        content: SingleChildScrollView(child: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${widget.issue.item.name} · ${widget.issue.remainingQuantity} unit(s) remain',
                style: const TextStyle(color: cyMuted, fontSize: 11)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _used,
                enabled: !_busy && !_retrySameRequest,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) { _changed(); setState(() {}); },
                decoration: const InputDecoration(labelText: 'Used'),
                validator: (_) {
                  final value = int.tryParse(_used.text);
                  if (value == null || value > 1000000) return 'Enter a valid quantity.';
                  if (sum < 1) return 'Record at least one used or returned unit.';
                  if (sum > widget.issue.remainingQuantity) {
                    return 'The total cannot exceed ${widget.issue.remainingQuantity}.';
                  }
                  return null;
                },
              )),
              const SizedBox(width: 9),
              Expanded(child: TextFormField(
                controller: _returned,
                enabled: !_busy && !_retrySameRequest,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) { _changed(); setState(() {}); },
                decoration: const InputDecoration(labelText: 'Returned'),
                validator: (_) {
                  final value = int.tryParse(_returned.text);
                  if (value == null || value > 1000000) return 'Enter a valid quantity.';
                  if (sum < 1) return 'Record at least one used or returned unit.';
                  if (sum > widget.issue.remainingQuantity) {
                    return 'The total cannot exceed ${widget.issue.remainingQuantity}.';
                  }
                  return null;
                },
              )),
            ]),
            const SizedBox(height: 7),
            Text('Accounting for $sum of ${widget.issue.remainingQuantity} remaining unit(s).',
                style: const TextStyle(color: cyMuted, fontSize: 10)),
            const SizedBox(height: 9),
            TextFormField(
              controller: _reason,
              enabled: !_busy && !_retrySameRequest,
              onChanged: (_) => _changed(),
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'Note (optional)', alignLabelWithHint: true),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              InfoBanner(_error!, color: const Color(0xFF9C3C2E)),
            ],
          ]),
        )),
        actions: [
          if (_retrySameRequest)
            TextButton(
              onPressed: _busy ? null : _confirmClose,
              child: const Text('Close and check history'),
            )
          else
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox.square(dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_retrySameRequest ? 'Retry safely' : 'Save reconciliation'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClose() async {
    final close = await _confirmPendingRequestClose(context);
    if (close && mounted) Navigator.pop(context, false);
  }
}

Future<bool> _confirmPendingRequestClose(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Check stock history first'),
        content: const Text(
          'The last request did not receive a clear response. It may already be '
          'recorded. Check the item’s stock history before submitting another change.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep request open'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Close'),
          ),
        ],
      ),
    ) ?? false;
