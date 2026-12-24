import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/products.dart';
import '../tables/purchase_order_items.dart';
import '../tables/purchase_orders.dart';
import '../tables/suppliers.dart';

part 'purchase_order_dao.g.dart';

class PurchaseOrderItemView {
  const PurchaseOrderItemView({required this.item, required this.product});

  final PurchaseOrderItemRow item;
  final ProductRow product;
}

class PurchaseOrderView {
  const PurchaseOrderView({required this.header, required this.supplier, required this.items});

  final PurchaseOrderRow header;
  final SupplierRow supplier;
  final List<PurchaseOrderItemView> items;
}

@DriftAccessor(tables: [PurchaseOrders, PurchaseOrderItems, Suppliers, Products])
class PurchaseOrderDao extends DatabaseAccessor<AppDatabase> with _$PurchaseOrderDaoMixin {
  PurchaseOrderDao(super.attachedDatabase);

  Stream<List<PurchaseOrderView>> watchList(String businessId, {PurchaseOrderStatus? status}) {
    final headersQuery = select(purchaseOrders)..where((po) => po.businessId.equals(businessId));
    if (status != null) {
      headersQuery.where((po) => po.status.equalsValue(status));
    }
    headersQuery.orderBy([(po) => OrderingTerm.desc(po.createdAt)]);

    return headersQuery.watch().asyncMap((headers) async {
      if (headers.isEmpty) return const <PurchaseOrderView>[];
      final supplierIds = headers.map((h) => h.supplierId).toSet().toList();
      final orderIds = headers.map((h) => h.id).toList();

      final supplierRows = await (select(
        suppliers,
      )..where((s) => s.businessId.equals(businessId) & s.id.isIn(supplierIds))).get();
      final supplierMap = {for (final s in supplierRows) s.id: s};

      final itemJoin = select(purchaseOrderItems).join([
        innerJoin(products, products.id.equalsExp(purchaseOrderItems.productId)),
      ])..where(purchaseOrderItems.businessId.equals(businessId) & purchaseOrderItems.orderId.isIn(orderIds));

      final joinedItems = await itemJoin.get();
      final itemsByOrder = <String, List<PurchaseOrderItemView>>{};
      for (final row in joinedItems) {
        final item = row.readTable(purchaseOrderItems);
        final prod = row.readTable(products);
        itemsByOrder.putIfAbsent(item.orderId, () => []).add(PurchaseOrderItemView(item: item, product: prod));
      }

      return [
        for (final h in headers)
          if (supplierMap[h.supplierId] != null)
            PurchaseOrderView(header: h, supplier: supplierMap[h.supplierId]!, items: itemsByOrder[h.id] ?? const []),
      ];
    });
  }

  Future<PurchaseOrderView?> getView(String businessId, String orderId) async {
    final header = await (select(
      purchaseOrders,
    )..where((po) => po.businessId.equals(businessId) & po.id.equals(orderId))).getSingleOrNull();
    if (header == null) return null;
    final supplier = await (select(
      suppliers,
    )..where((s) => s.businessId.equals(businessId) & s.id.equals(header.supplierId))).getSingleOrNull();
    if (supplier == null) return null;

    final joined = await (select(purchaseOrderItems).join([
      innerJoin(products, products.id.equalsExp(purchaseOrderItems.productId)),
    ])..where(purchaseOrderItems.businessId.equals(businessId) & purchaseOrderItems.orderId.equals(orderId))).get();

    final items = [
      for (final row in joined)
        PurchaseOrderItemView(item: row.readTable(purchaseOrderItems), product: row.readTable(products)),
    ];
    return PurchaseOrderView(header: header, supplier: supplier, items: items);
  }

  Future<int> countOrdersForPrefix(String businessId, String prefix) async {
    final rows = await (select(
      purchaseOrders,
    )..where((po) => po.businessId.equals(businessId) & po.orderNumber.like('$prefix%'))).get();
    var maxNum = 0;
    for (final row in rows) {
      final tail = row.orderNumber.substring(prefix.length);
      final parsed = int.tryParse(tail);
      if (parsed != null && parsed > maxNum) maxNum = parsed;
    }
    return maxNum + 1;
  }

  Future<void> insertHeader(PurchaseOrdersCompanion row) => into(purchaseOrders).insert(row);

  Future<void> insertItem(PurchaseOrderItemsCompanion row) => into(purchaseOrderItems).insert(row);

  Future<void> updateHeader(String businessId, String id, PurchaseOrdersCompanion patch) =>
      (update(purchaseOrders)..where((po) => po.businessId.equals(businessId) & po.id.equals(id))).write(patch);
}
