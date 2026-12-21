import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/data/datasources/local/daos/transaction_dao.dart';
import 'package:stokflow/domain/entities/audit_log.dart';
import 'package:stokflow/domain/entities/category.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/staff_member.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

/// Baris DB -> entitas domain. Semua waktu dinormalkan ke UTC.
Product productFromRow(ProductRow r) => Product(
  id: r.id,
  businessId: r.businessId,
  skuBarcode: r.skuBarcode,
  name: r.name,
  category: r.category,
  categoryId: r.categoryId,
  unit: r.unit,
  costPrice: r.costPrice,
  sellingPrice: r.sellingPrice,
  currentStock: r.currentStock,
  minStock: r.minStock,
  status: r.status,
  syncStatus: r.syncStatus,
  syncErrorCode: r.syncErrorCode,
  createdAt: r.createdAt.toUtc(),
  updatedAt: r.updatedAt.toUtc(),
);

StaffMember staffMemberFromRow(StaffMemberRow r) => StaffMember(
  id: r.id,
  businessId: r.businessId,
  name: r.name,
  identifier: r.identifier,
  role: r.role,
  status: r.status,
  canViewCostPrice: r.canViewCostPrice,
  createdAt: r.createdAt.toUtc(),
  updatedAt: r.updatedAt.toUtc(),
);

ProductCategory categoryFromRow(CategoryRow r) => ProductCategory(
  id: r.id,
  businessId: r.businessId,
  name: r.name,
  createdAt: r.createdAt.toUtc(),
  updatedAt: r.updatedAt.toUtc(),
);

AuditLog auditLogFromRow(AuditLogRow r) => AuditLog(
  id: r.id,
  businessId: r.businessId,
  actorId: r.actorId,
  actorName: r.actorName,
  actorRole: r.actorRole,
  action: r.action,
  entityType: r.entityType,
  entityId: r.entityId,
  summary: r.summary,
  createdAt: r.createdAt.toUtc(),
);

StockTransaction transactionFromView(TransactionView v) => StockTransaction(
  id: v.header.id,
  businessId: v.header.businessId,
  number: v.header.transactionNumber,
  type: v.header.type,
  notes: v.header.notes,
  createdBy: v.header.createdBy,
  transactionAt: v.header.transactionAt.toUtc(),
  createdAt: v.header.createdAt.toUtc(),
  syncStatus: v.header.syncStatus,
  syncErrorCode: v.header.syncErrorCode,
  items: [
    for (final i in v.items)
      StockTransactionItem(
        id: i.item.id,
        productId: i.item.productId,
        productName: i.product.name,
        unit: i.product.unit,
        quantity: i.item.quantity,
        unitCostSnapshot: i.item.unitCostSnapshot,
      ),
  ],
);
