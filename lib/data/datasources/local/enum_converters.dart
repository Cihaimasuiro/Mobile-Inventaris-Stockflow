import 'package:drift/drift.dart';
import 'package:stokflow/domain/entities/enums.dart';

/// Kolom enum disimpan sebagai nilai `wire` (ACTIVE, PENDING, STOCK_IN, ...) agar sama
/// dengan API backend dan mudah dibaca saat debugging DB.
class ProductStatusConverter extends TypeConverter<ProductStatus, String> {
  const ProductStatusConverter();

  @override
  ProductStatus fromSql(String fromDb) => ProductStatus.fromWire(fromDb);

  @override
  String toSql(ProductStatus value) => value.wire;
}

class SyncStatusConverter extends TypeConverter<SyncStatus, String> {
  const SyncStatusConverter();

  @override
  SyncStatus fromSql(String fromDb) => SyncStatus.fromWire(fromDb);

  @override
  String toSql(SyncStatus value) => value.wire;
}

class TransactionTypeConverter extends TypeConverter<TransactionType, String> {
  const TransactionTypeConverter();

  @override
  TransactionType fromSql(String fromDb) => TransactionType.fromWire(fromDb);

  @override
  String toSql(TransactionType value) => value.wire;
}

class BusinessStatusConverter extends TypeConverter<BusinessStatus, String> {
  const BusinessStatusConverter();

  @override
  BusinessStatus fromSql(String fromDb) => BusinessStatus.fromWire(fromDb);

  @override
  String toSql(BusinessStatus value) => value.wire;
}

class UserRoleConverter extends TypeConverter<UserRole, String> {
  const UserRoleConverter();

  @override
  UserRole fromSql(String fromDb) => UserRole.fromWire(fromDb);

  @override
  String toSql(UserRole value) => value.wire;
}

class AuditActionConverter extends TypeConverter<AuditAction, String> {
  const AuditActionConverter();

  @override
  AuditAction fromSql(String fromDb) => AuditAction.fromWire(fromDb);

  @override
  String toSql(AuditAction value) => value.wire;
}

class StaffStatusConverter extends TypeConverter<StaffStatus, String> {
  const StaffStatusConverter();

  @override
  StaffStatus fromSql(String fromDb) => StaffStatus.fromWire(fromDb);

  @override
  String toSql(StaffStatus value) => value.wire;
}

class SupplierStatusConverter extends TypeConverter<SupplierStatus, String> {
  const SupplierStatusConverter();

  @override
  SupplierStatus fromSql(String fromDb) => SupplierStatus.fromWire(fromDb);

  @override
  String toSql(SupplierStatus value) => value.wire;
}

class PurchaseOrderStatusConverter extends TypeConverter<PurchaseOrderStatus, String> {
  const PurchaseOrderStatusConverter();

  @override
  PurchaseOrderStatus fromSql(String fromDb) => PurchaseOrderStatus.fromWire(fromDb);

  @override
  String toSql(PurchaseOrderStatus value) => value.wire;
}

class InactiveReasonConverter extends TypeConverter<InactiveReason, String> {
  const InactiveReasonConverter();

  @override
  InactiveReason fromSql(String fromDb) => InactiveReason.fromWire(fromDb) ?? InactiveReason.manual;

  @override
  String toSql(InactiveReason value) => value.wire;
}
