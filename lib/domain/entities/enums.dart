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
  staffStatusChanged('STAFF_STATUS_CHANGED', 'Status Staf');

  const AuditAction(this.wire, this.label);
  final String wire;
  final String label;

  static AuditAction fromWire(String value) => values.firstWhere(
    (e) => e.wire == value,
    orElse: () => throw ArgumentError.value(value, 'value', 'AuditAction tidak dikenal'),
  );
}
