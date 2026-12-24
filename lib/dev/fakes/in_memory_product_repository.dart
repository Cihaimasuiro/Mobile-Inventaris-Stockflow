import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/inputs.dart';
import '../../domain/entities/product.dart';
import '../../domain/repositories/product_repository.dart';
import '../../domain/validation/product_input_validator.dart';
import 'fake_backend.dart';

/// Fake ProductRepository. Perilaku HARUS identik dengan implementasi Drift
/// (dijaga oleh `test/contract/repository_contract.dart`).
class InMemoryProductRepository implements ProductRepository {
  InMemoryProductRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  String get _businessId => _session().businessId;

  @override
  Stream<List<Product>> watchProducts({
    String query = '',
    bool includeArchived = false,
    String? category,
    ProductStockFilter stockFilter = ProductStockFilter.all,
  }) => _backend.watch(() => _list(query, includeArchived, category, stockFilter));

  @override
  Stream<List<String>> watchCategories() => _backend.watch(() {
    final seen = <String>{};
    for (final p in _backend.products) {
      if (p.businessId != _businessId || !p.isActive) continue;
      final cat = p.category?.trim();
      if (cat != null && cat.isNotEmpty) seen.add(cat);
    }
    return seen.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  });

  @override
  Stream<Product?> watchProduct(String id) => _backend.watch(() => _backend.findProduct(_businessId, id));

  @override
  Future<Product?> findByBarcode(String barcode) async {
    final code = normalizeBarcode(barcode);
    if (code == null) return null;
    final lower = code.toLowerCase();
    for (final p in _backend.products) {
      if (p.businessId == _businessId && p.isActive && p.skuBarcode?.toLowerCase() == lower) return p;
    }
    return null;
  }

  void _requireManagePermission() {
    if (!_session().canManageProducts) throw const ForbiddenException();
  }

  void _recordAudit({
    required AuditAction action,
    required String productId,
    required String summary,
    required DateTime at,
  }) {
    final session = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: session.businessId,
        actorId: session.userId,
        actorName: session.userName,
        actorRole: session.role,
        action: action,
        entityType: 'PRODUCT',
        entityId: productId,
        summary: summary,
        createdAt: at,
      ),
    );
  }

  String? _ensureCategoryId(String? categoryName, DateTime now) {
    if (categoryName == null || categoryName.isEmpty) return null;
    for (final c in _backend.categories) {
      if (c.businessId == _businessId && c.name.toLowerCase() == categoryName.toLowerCase()) {
        return c.id;
      }
    }
    final id = _backend.ids.newId();
    _backend.categories.add(
      ProductCategory(id: id, businessId: _businessId, name: categoryName, createdAt: now, updatedAt: now),
    );
    return id;
  }

  @override
  Future<Product> create(ProductInput input, {int initialStock = 0}) async {
    _requireManagePermission();
    _requireActiveBusiness();
    final errors = validateProductInput(input, initialStock: initialStock);
    if (errors.isNotEmpty) throw ValidationException(errors);
    final barcode = normalizeBarcode(input.skuBarcode);
    final category = normalizeCategory(input.category);
    _ensureBarcodeFree(barcode);

    final now = clock.now().toUtc();
    final categoryId = _ensureCategoryId(category, now);
    final trimmedName = input.name.trim();
    final trimmedUnit = input.unit.trim();
    final product = Product(
      id: _backend.ids.newId(),
      businessId: _businessId,
      skuBarcode: barcode,
      name: trimmedName,
      category: category,
      categoryId: categoryId,
      unit: trimmedUnit,
      costPrice: input.costPrice,
      sellingPrice: input.sellingPrice,
      currentStock: initialStock,
      minStock: input.minStock,
      status: ProductStatus.active,
      syncStatus: SyncStatus.pending,
      createdAt: now,
      updatedAt: now,
    );
    _backend.products.add(product);
    _recordAudit(
      action: AuditAction.productCreated,
      productId: product.id,
      summary: 'Tambah produk "$trimmedName" (stok awal $initialStock $trimmedUnit)',
      at: now,
    );
    _backend.notify();
    return product;
  }

  @override
  Future<Product> update(String id, ProductInput input) async {
    _requireManagePermission();
    _requireActiveBusiness();
    final existing =
        _backend.findProduct(_businessId, id) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
    if (!existing.isActive) throw ProductArchivedException(id);
    final errors = validateProductInput(input);
    if (errors.isNotEmpty) throw ValidationException(errors);
    final barcode = normalizeBarcode(input.skuBarcode);
    final category = normalizeCategory(input.category);
    _ensureBarcodeFree(barcode, exceptId: id);

    final now = clock.now().toUtc();
    final categoryId = _ensureCategoryId(category, now);
    final trimmedName = input.name.trim();
    final updated = existing.copyWith(
      name: trimmedName,
      category: category,
      categoryId: categoryId,
      unit: input.unit.trim(),
      costPrice: input.costPrice,
      sellingPrice: input.sellingPrice,
      minStock: input.minStock,
      skuBarcode: barcode,
      syncStatus: SyncStatus.pending,
      syncErrorCode: null,
      updatedAt: now,
    );
    _backend.replaceProduct(updated);
    _recordAudit(action: AuditAction.productUpdated, productId: id, summary: 'Perbarui produk "$trimmedName"', at: now);
    _backend.notify();
    return updated;
  }

  @override
  Future<void> archive(String id) async {
    _requireManagePermission();
    _requireActiveBusiness();
    final existing =
        _backend.findProduct(_businessId, id) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
    if (!existing.isActive) return;
    final now = clock.now().toUtc();
    _backend.replaceProduct(
      existing.copyWith(
        status: ProductStatus.archived,
        syncStatus: SyncStatus.pending,
        syncErrorCode: null,
        updatedAt: now,
      ),
    );
    _recordAudit(
      action: AuditAction.productArchived,
      productId: id,
      summary: 'Arsipkan produk "${existing.name}"',
      at: now,
    );
    _backend.notify();
  }

  @override
  Future<Product> unarchive(String id) async {
    _requireManagePermission();
    _requireActiveBusiness();
    final existing =
        _backend.findProduct(_businessId, id) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
    if (existing.isActive) return existing;
    _ensureBarcodeFree(existing.skuBarcode, exceptId: id);
    final now = clock.now().toUtc();
    final restored = existing.copyWith(
      status: ProductStatus.active,
      syncStatus: SyncStatus.pending,
      syncErrorCode: null,
      updatedAt: now,
    );
    _backend.replaceProduct(restored);
    _recordAudit(
      action: AuditAction.productUnarchived,
      productId: id,
      summary: 'Aktifkan kembali produk "${existing.name}"',
      at: now,
    );
    _backend.notify();
    return restored;
  }

  void _requireActiveBusiness() {
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();
  }

  void _ensureBarcodeFree(String? barcode, {String? exceptId}) {
    if (barcode == null) return;
    for (final p in _backend.products) {
      if (p.businessId == _businessId && p.isActive && p.skuBarcode == barcode && p.id != exceptId) {
        throw DuplicateBarcodeException(barcode);
      }
    }
  }

  List<Product> _list(String query, bool includeArchived, String? category, ProductStockFilter stockFilter) {
    final q = query.trim().toLowerCase();
    final cat = category?.trim().toLowerCase();
    final result = _backend.products.where((p) {
      if (p.businessId != _businessId) return false;
      if (!includeArchived && !p.isActive) return false;
      if (cat != null && cat.isNotEmpty && (p.category?.trim().toLowerCase() ?? '') != cat) return false;
      switch (stockFilter) {
        case ProductStockFilter.all:
          break;
        case ProductStockFilter.inStock:
          if (p.currentStock <= 0) return false;
        case ProductStockFilter.lowStock:
          if (!p.isLowStock) return false;
        case ProductStockFilter.outOfStock:
          if (p.currentStock != 0) return false;
      }
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) || (p.skuBarcode?.toLowerCase().contains(q) ?? false);
    }).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }
}
