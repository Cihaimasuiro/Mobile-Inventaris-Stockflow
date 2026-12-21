import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/repositories/product_repository.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';

import 'business_guard.dart';

/// ProductRepository di atas Drift, terikat ke satu sesi (bisnis).
/// Perilaku dijaga identik dengan fake lewat `test/contract/repository_contract.dart`.
class DriftProductRepository implements ProductRepository {
  DriftProductRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  @override
  Stream<List<Product>> watchProducts({
    String query = '',
    bool includeArchived = false,
    String? category,
    ProductStockFilter stockFilter = ProductStockFilter.all,
  }) => _db.productDao
      .watchList(
        _businessId,
        query: query,
        includeArchived: includeArchived,
        category: category,
        stockFilter: stockFilter,
      )
      .map((rows) => rows.map(productFromRow).toList());

  @override
  Stream<List<String>> watchCategories() => _db.productDao.watchCategories(_businessId);

  @override
  Stream<Product?> watchProduct(String id) =>
      _db.productDao.watchById(_businessId, id).map((row) => row == null ? null : productFromRow(row));

  @override
  Future<Product?> findByBarcode(String barcode) async {
    final code = normalizeBarcode(barcode);
    if (code == null) return null;
    final row = await _db.productDao.findActiveByBarcode(_businessId, code);
    return row == null ? null : productFromRow(row);
  }

  void _requireManagePermission() {
    if (!_session.canManageProducts) throw const ForbiddenException();
  }

  Future<void> _recordAudit({
    required AuditAction action,
    required String productId,
    required String summary,
    required DateTime at,
  }) => _db.auditLogDao.insertRow(
    AuditLogsCompanion.insert(
      id: _ids.newId(),
      businessId: _businessId,
      actorId: _session.userId,
      actorName: _session.userName,
      actorRole: _session.role,
      action: action,
      entityType: 'PRODUCT',
      entityId: productId,
      summary: summary,
      createdAt: at,
    ),
  );

  Future<String?> _ensureCategoryId(String? categoryName, DateTime now) async {
    if (categoryName == null || categoryName.isEmpty) return null;
    final existing = await _db.categoryDao.findByName(_businessId, categoryName);
    if (existing != null) return existing.id;
    final id = _ids.newId();
    await _db.categoryDao.insertRow(
      CategoriesCompanion.insert(id: id, businessId: _businessId, name: categoryName, createdAt: now, updatedAt: now),
    );
    return id;
  }

  @override
  Future<Product> create(ProductInput input, {int initialStock = 0}) {
    return _db.transaction(() async {
      _requireManagePermission();
      await requireActiveBusiness(_db, _businessId);
      final errors = validateProductInput(input, initialStock: initialStock);
      if (errors.isNotEmpty) throw ValidationException(errors);
      final barcode = normalizeBarcode(input.skuBarcode);
      final category = normalizeCategory(input.category);
      if (barcode != null && await _db.productDao.isBarcodeTaken(_businessId, barcode)) {
        throw DuplicateBarcodeException(barcode);
      }
      final now = clock.now().toUtc();
      final categoryId = await _ensureCategoryId(category, now);
      final id = _ids.newId();
      final trimmedName = input.name.trim();
      await _db.productDao.insertRow(
        ProductsCompanion.insert(
          id: id,
          businessId: _businessId,
          name: trimmedName,
          unit: input.unit.trim(),
          status: ProductStatus.active,
          syncStatus: SyncStatus.pending,
          createdAt: now,
          updatedAt: now,
          skuBarcode: Value(barcode),
          category: Value(category),
          categoryId: Value(categoryId),
          costPrice: Value(input.costPrice),
          sellingPrice: Value(input.sellingPrice),
          currentStock: Value(initialStock),
          minStock: Value(input.minStock),
        ),
      );
      await _recordAudit(
        action: AuditAction.productCreated,
        productId: id,
        summary: 'Tambah produk "$trimmedName" (stok awal $initialStock ${input.unit.trim()})',
        at: now,
      );
      return productFromRow((await _db.productDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<Product> update(String id, ProductInput input) {
    return _db.transaction(() async {
      _requireManagePermission();
      await requireActiveBusiness(_db, _businessId);
      final existing =
          await _db.productDao.getById(_businessId, id) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
      if (existing.status == ProductStatus.archived) throw ProductArchivedException(id);
      final errors = validateProductInput(input);
      if (errors.isNotEmpty) throw ValidationException(errors);
      final barcode = normalizeBarcode(input.skuBarcode);
      final category = normalizeCategory(input.category);
      if (barcode != null && await _db.productDao.isBarcodeTaken(_businessId, barcode, exceptId: id)) {
        throw DuplicateBarcodeException(barcode);
      }

      final now = clock.now().toUtc();
      final categoryId = await _ensureCategoryId(category, now);
      final trimmedName = input.name.trim();
      // Stok sengaja tidak ikut: stok hanya berubah lewat transaksi.
      await _db.productDao.updateRow(
        _businessId,
        id,
        ProductsCompanion(
          name: Value(trimmedName),
          unit: Value(input.unit.trim()),
          category: Value(category),
          categoryId: Value(categoryId),
          costPrice: Value(input.costPrice),
          sellingPrice: Value(input.sellingPrice),
          minStock: Value(input.minStock),
          skuBarcode: Value(barcode),
          syncStatus: const Value(SyncStatus.pending),
          syncErrorCode: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await _recordAudit(
        action: AuditAction.productUpdated,
        productId: id,
        summary: 'Perbarui produk "$trimmedName"',
        at: now,
      );
      return productFromRow((await _db.productDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<void> archive(String id) {
    return _db.transaction(() async {
      _requireManagePermission();
      await requireActiveBusiness(_db, _businessId);
      final existing = await _db.productDao.getById(_businessId, id);
      if (existing == null) throw const NotFoundException('Produk tidak ditemukan.');
      if (existing.status == ProductStatus.archived) return;
      final now = clock.now().toUtc();
      await _db.productDao.updateRow(
        _businessId,
        id,
        ProductsCompanion(
          status: const Value(ProductStatus.archived),
          syncStatus: const Value(SyncStatus.pending),
          syncErrorCode: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await _recordAudit(
        action: AuditAction.productArchived,
        productId: id,
        summary: 'Arsipkan produk "${existing.name}"',
        at: now,
      );
    });
  }

  @override
  Future<Product> unarchive(String id) {
    return _db.transaction(() async {
      _requireManagePermission();
      await requireActiveBusiness(_db, _businessId);
      final existing =
          await _db.productDao.getById(_businessId, id) ?? (throw const NotFoundException('Produk tidak ditemukan.'));
      if (existing.status == ProductStatus.active) return productFromRow(existing);
      final barcode = existing.skuBarcode;
      if (barcode != null && await _db.productDao.isBarcodeTaken(_businessId, barcode, exceptId: id)) {
        throw DuplicateBarcodeException(barcode);
      }
      final now = clock.now().toUtc();
      await _db.productDao.updateRow(
        _businessId,
        id,
        ProductsCompanion(
          status: const Value(ProductStatus.active),
          syncStatus: const Value(SyncStatus.pending),
          syncErrorCode: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await _recordAudit(
        action: AuditAction.productUnarchived,
        productId: id,
        summary: 'Aktifkan kembali produk "${existing.name}"',
        at: now,
      );
      return productFromRow((await _db.productDao.getById(_businessId, id))!);
    });
  }
}
