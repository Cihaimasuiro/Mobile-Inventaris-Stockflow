/// Enum domain bersama. `wire` = nilai persis yang dipakai API backend dan kolom DB lokal.
library;

enum ProductStatus {
  active('ACTIVE'),
  archived('ARCHIVED');

  const ProductStatus(this.wire);
  final String wire;

  static ProductStatus fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'ProductStatus tidak dikenal'),
  );
}

enum TransactionType {
  stockIn('STOCK_IN'),
  stockOut('STOCK_OUT');

  const TransactionType(this.wire);
  final String wire;

  static TransactionType fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'TransactionType tidak dikenal'),
  );
}

enum SyncStatus {
  pending('PENDING'),
  synced('SYNCED'),
  failed('FAILED');

  const SyncStatus(this.wire);
  final String wire;

  static SyncStatus fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'SyncStatus tidak dikenal'),
  );
}

enum BusinessStatus {
  active('ACTIVE'),
  inactive('INACTIVE'),
  suspended('SUSPENDED');

  const BusinessStatus(this.wire);
  final String wire;

  static BusinessStatus fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'BusinessStatus tidak dikenal'),
  );
}

/// Masalah sinkronisasi yang perlu tindakan pengguna (bukan sekadar offline).
enum SyncIssue { authRequired, businessInactive }

/// Peran pengguna dalam satu bisnis (PRD Fase 2: OWNER vs STAFF).
enum UserRole {
  owner('OWNER', 'Owner'),
  staff('STAFF', 'Staf'),
  superAdmin('SUPER_ADMIN', 'Admin');

  const UserRole(this.wire, this.label);
  final String wire;
  final String label;

  static UserRole fromWire(String? value) {
    if (value == null || value.isEmpty) return UserRole.owner;
    final upper = value.trim().toUpperCase();
    for (final role in values) {
      if (role.wire == upper) return role;
    }
    return UserRole.owner;
  }
}

/// Filter ketersediaan stok pada katalog produk (Fase 2 & Fase 3A).
enum ProductStockFilter { all, inStock, lowStock, outOfStock }

/// Status anggota staf toko (PRD Fase 2: aktif / nonaktif lunak tanpa hard delete).
enum StaffStatus {
  active('ACTIVE', 'Aktif'),
  inactive('INACTIVE', 'Nonaktif');

  const StaffStatus(this.wire, this.label);
  final String wire;
  final String label;

  static StaffStatus fromWire(String value) =>
      values.firstWhere((e) => e.wire == value.trim().toUpperCase(), orElse: () => StaffStatus.active);
}

/// Kanal pengiriman OTP verifikasi kontak (PRD Fase 2, FR-23).
enum OtpChannel {
  email('EMAIL', 'Email'),
  phone('PHONE', 'Nomor HP');

  const OtpChannel(this.wire, this.label);
  final String wire;
  final String label;

  static OtpChannel fromDestination(String destination) =>
      destination.trim().contains('@') ? OtpChannel.email : OtpChannel.phone;

  static OtpChannel fromWire(String? value) =>
      values.firstWhere((e) => e.wire == value?.trim().toUpperCase(), orElse: () => OtpChannel.email);
}

/// Tujuan kode OTP (PRD Section 13.6).
enum OtpPurpose {
  register('REGISTER'),
  resetPassword('RESET_PASSWORD');

  const OtpPurpose(this.wire);
  final String wire;
}

/// Status supplier (soft archive, PRD Fase 3).
enum SupplierStatus {
  active('ACTIVE', 'Aktif'),
  archived('ARCHIVED', 'Arsip');

  const SupplierStatus(this.wire, this.label);
  final String wire;
  final String label;

  static SupplierStatus fromWire(String value) =>
      values.firstWhere((e) => e.wire == value.trim().toUpperCase(), orElse: () => SupplierStatus.active);
}

/// Siklus status Purchase Order (PRD Fase 3).
enum PurchaseOrderStatus {
  draft('DRAFT', 'Draft'),
  ordered('ORDERED', 'Dipesan'),
  received('RECEIVED', 'Diterima'),
  cancelled('CANCELLED', 'Dibatalkan');

  const PurchaseOrderStatus(this.wire, this.label);
  final String wire;
  final String label;

  static PurchaseOrderStatus fromWire(String value) =>
      values.firstWhere((e) => e.wire == value.trim().toUpperCase(), orElse: () => PurchaseOrderStatus.draft);
}

/// Alasan penonaktifan akun (PRD Fase 3 Section 13.2 & Aturan Bisnis 6).
enum InactiveReason {
  manual('MANUAL', 'Manual'),
  businessInactive('BUSINESS_INACTIVE', 'Bisnis Nonaktif');

  const InactiveReason(this.wire, this.label);
  final String wire;
  final String label;

  static InactiveReason? fromWire(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final upper = value.trim().toUpperCase();
    for (final item in values) {
      if (item.wire == upper) return item;
    }
    return null;
  }
}

/// Jenis aktivitas penting yang dicatat di jejak audit lokal (`audit_logs`).
enum AuditAction {
  productCreated('PRODUCT_CREATED', 'Tambah Produk'),
  productUpdated('PRODUCT_UPDATED', 'Ubah Produk'),
  productArchived('PRODUCT_ARCHIVED', 'Arsip Produk'),
  productUnarchived('PRODUCT_UNARCHIVED', 'Aktifkan Produk'),
  stockIn('STOCK_IN', 'Barang Masuk'),
  stockOut('STOCK_OUT', 'Barang Keluar'),
  stockOpnameRecorded('STOCK_OPNAME', 'Stock Opname'),
  reportExported('REPORT_EXPORTED', 'Ekspor Laporan'),
  profileUpdated('PROFILE_UPDATED', 'Ubah Profil'),
  staffCreated('STAFF_CREATED', 'Tambah Staf'),
  staffStatusChanged('STAFF_STATUS_CHANGED', 'Status Staf'),
  staffPermissionChanged('STAFF_PERMISSION_CHANGED', 'Izin Staf'),
  categoryCreated('CATEGORY_CREATED', 'Tambah Kategori'),
  categoryUpdated('CATEGORY_UPDATED', 'Ubah Kategori'),
  categoryDeleted('CATEGORY_DELETED', 'Hapus Kategori'),
  supplierCreated('SUPPLIER_CREATED', 'Tambah Supplier'),
  supplierUpdated('SUPPLIER_UPDATED', 'Ubah Supplier'),
  supplierStatusChanged('SUPPLIER_STATUS_CHANGED', 'Status Supplier'),
  purchaseOrderCreated('PO_CREATED', 'Buat PO'),
  purchaseOrderReceived('PO_RECEIVED', 'Terima PO'),
  purchaseOrderCancelled('PO_CANCELLED', 'Batal PO'),
  batchAdded('BATCH_ADDED', 'Catat Batch'),
  businessDeactivated('BUSINESS_DEACTIVATED', 'Nonaktifkan Bisnis'),
  businessActivated('BUSINESS_ACTIVATED', 'Aktifkan Bisnis'),
  accountUpdated('ACCOUNT_UPDATED', 'Ubah Akun');

  const AuditAction(this.wire, this.label);
  final String wire;
  final String label;

  static AuditAction fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'AuditAction tidak dikenal'),
  );
}
