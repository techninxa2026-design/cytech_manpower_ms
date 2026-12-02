import 'dart:math';

class InventoryItem {
  const InventoryItem({
    required this.id,
    required this.name,
    required this.shopName,
    required this.shopAddress,
    this.supplierId,
    this.unitPrice,
    required this.quantityOnHand,
    required this.isArchived,
    required this.rowVersion,
    this.createdAtUtc,
    this.updatedAtUtc,
    this.photoUrl,
    this.businessCardUrl,
  });

  final String id;
  final String name;
  final String shopName;
  final String shopAddress;
  final String? supplierId;
  /// Kept as a string so BDT decimal input survives the API round-trip exactly.
  final String? unitPrice;
  final int quantityOnHand;
  final bool isArchived;
  final String rowVersion;
  final DateTime? createdAtUtc;
  final DateTime? updatedAtUtc;
  final String? photoUrl;
  final String? businessCardUrl;

  factory InventoryItem.fromJson(Map<String, dynamic> json) => InventoryItem(
        id: json['id'] as String,
        name: (json['name'] ?? '').toString(),
        shopName: (json['supplierName'] ?? json['shopName'] ?? '').toString(),
        shopAddress: (json['supplierAddress'] ?? json['shopAddress'] ?? '').toString(),
        supplierId: json['supplierId']?.toString(),
        unitPrice: json['unitPrice']?.toString(),
        quantityOnHand: (json['quantityOnHand'] as num?)?.toInt() ?? 0,
        isArchived: json['isArchived'] == true,
        rowVersion: (json['rowVersion'] ?? '').toString(),
        createdAtUtc: DateTime.tryParse((json['createdAtUtc'] ?? '').toString()),
        updatedAtUtc: DateTime.tryParse((json['updatedAtUtc'] ?? '').toString()),
        photoUrl: json['photoUrl'] as String?,
        businessCardUrl: json['businessCardUrl'] as String?,
      );
}

class InventorySupplier {
  const InventorySupplier({
    required this.id,
    required this.name,
    required this.address,
    this.productCount = 0,
    this.activeProductCount = 0,
    this.inStockProductCount = 0,
    this.outOfStockProductCount = 0,
    this.archivedProductCount = 0,
    this.unpricedProductCount = 0,
    this.unitsOnHand = 0,
    this.estimatedStockValue = '0',
    this.rowVersion = '',
  });

  final String id;
  final String name;
  final String address;
  final int productCount;
  final int activeProductCount;
  final int inStockProductCount;
  final int outOfStockProductCount;
  final int archivedProductCount;
  final int unpricedProductCount;
  final int unitsOnHand;
  final String estimatedStockValue;
  final String rowVersion;

  factory InventorySupplier.fromJson(Map<String, dynamic> json) =>
      InventorySupplier(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        address: (json['address'] ?? '').toString(),
        productCount: (json['productCount'] as num?)?.toInt() ?? 0,
        activeProductCount: (json['activeProductCount'] as num?)?.toInt() ?? 0,
        inStockProductCount: (json['inStockProductCount'] as num?)?.toInt() ?? 0,
        outOfStockProductCount:
            (json['outOfStockProductCount'] as num?)?.toInt() ?? 0,
        archivedProductCount:
            (json['archivedProductCount'] as num?)?.toInt() ?? 0,
        unpricedProductCount:
            (json['unpricedProductCount'] as num?)?.toInt() ?? 0,
        unitsOnHand: (json['unitsOnHand'] as num?)?.toInt() ?? 0,
        estimatedStockValue:
            (json['estimatedStockValue'] ?? json['inventoryValue'] ?? '0').toString(),
        rowVersion: (json['rowVersion'] ?? '').toString(),
      );
}

class InventorySupplierDetail {
  const InventorySupplierDetail({required this.supplier, required this.items});

  final InventorySupplier supplier;
  final List<InventoryItem> items;

  factory InventorySupplierDetail.fromJson(Map<String, dynamic> json) =>
      InventorySupplierDetail(
        supplier: InventorySupplier.fromJson({
          ...Map<String, dynamic>.from(json['profile'] as Map),
          ...Map<String, dynamic>.from(json['supplier'] as Map),
        }),
        items: (json['items'] as List? ?? [])
            .map((item) => InventoryItem.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList(),
      );
}

String formatInventoryBdt(Object? value) {
  if (value == null || value.toString().trim().isEmpty) return 'Not recorded';
  final amount = num.tryParse(value.toString());
  if (amount == null) return '${value.toString()} BDT';
  final fixed = amount.toStringAsFixed(2).split('.');
  final digits = fixed.first;
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    grouped.write(digits[i]);
    final remaining = digits.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) grouped.write(',');
  }
  return '${grouped.toString()}.${fixed.last} BDT';
}

class InventoryMovement {
  const InventoryMovement({
    required this.id,
    required this.itemId,
    required this.type,
    required this.quantity,
    required this.stockDelta,
    required this.actorName,
    required this.createdAtUtc,
    this.itemName,
    this.usedQuantity,
    this.returnedQuantity,
    this.targetIssueQuantity,
    this.recipientName,
    this.reason,
    this.shopNameSnapshot,
    this.shopAddressSnapshot,
  });

  final String id;
  final String itemId;
  final String type;
  final int quantity;
  final int stockDelta;
  final String actorName;
  final DateTime? createdAtUtc;
  final String? itemName;
  final int? usedQuantity;
  final int? returnedQuantity;
  final int? targetIssueQuantity;
  final String? recipientName;
  final String? reason;
  final String? shopNameSnapshot;
  final String? shopAddressSnapshot;

  factory InventoryMovement.fromJson(Map<String, dynamic> json) =>
      InventoryMovement(
        id: (json['id'] ?? '').toString(),
        itemId: (json['itemId'] ?? '').toString(),
        type: (json['type'] ?? '').toString(),
        quantity: (json['quantity'] as num?)?.toInt() ?? 0,
        stockDelta: (json['stockDelta'] as num?)?.toInt() ?? 0,
        actorName: (json['actorName'] ?? '').toString(),
        createdAtUtc: DateTime.tryParse((json['createdAtUtc'] ?? '').toString()),
        itemName: json['itemName'] as String?,
        usedQuantity: (json['usedQuantity'] as num?)?.toInt(),
        returnedQuantity: (json['returnedQuantity'] as num?)?.toInt(),
        targetIssueQuantity: (json['targetIssueQuantity'] as num?)?.toInt(),
        recipientName: json['recipientName'] as String?,
        reason: json['reason'] as String?,
        shopNameSnapshot: json['shopNameSnapshot'] as String?,
        shopAddressSnapshot: json['shopAddressSnapshot'] as String?,
      );
}

class InventoryIssue {
  const InventoryIssue({
    required this.issue,
    required this.item,
    required this.effectiveQuantity,
    required this.usedQuantity,
    required this.returnedQuantity,
    required this.remainingQuantity,
  });

  final InventoryMovement issue;
  final InventoryItem item;
  final int effectiveQuantity;
  final int usedQuantity;
  final int returnedQuantity;
  final int remainingQuantity;

  factory InventoryIssue.fromJson(Map<String, dynamic> json) => InventoryIssue(
        issue: InventoryMovement.fromJson(
            Map<String, dynamic>.from(json['issue'] as Map)),
        item: InventoryItem.fromJson(
            Map<String, dynamic>.from(json['item'] as Map)),
        effectiveQuantity: (json['effectiveQuantity'] as num?)?.toInt() ?? 0,
        usedQuantity: (json['usedQuantity'] as num?)?.toInt() ?? 0,
        returnedQuantity: (json['returnedQuantity'] as num?)?.toInt() ?? 0,
        remainingQuantity: (json['remainingQuantity'] as num?)?.toInt() ?? 0,
      );
}

class InventoryStockResult {
  const InventoryStockResult({
    required this.item,
    required this.movement,
    required this.replayed,
  });

  final InventoryItem item;
  final InventoryMovement movement;
  final bool replayed;

  factory InventoryStockResult.fromJson(Map<String, dynamic> json) =>
      InventoryStockResult(
        item: InventoryItem.fromJson(
            Map<String, dynamic>.from(json['item'] as Map)),
        movement: InventoryMovement.fromJson(
            Map<String, dynamic>.from(json['movement'] as Map)),
        replayed: json['replayed'] == true,
      );
}

/// Creates a standards-compliant UUID for stock endpoint idempotency.
String newInventoryRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
