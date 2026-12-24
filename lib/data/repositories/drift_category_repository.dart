import 'package:clock/clock.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/category.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/repositories/category_repository.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';

import 'business_guard.dart';

/// Implementasi [CategoryRepository] berbasis Drift SQLite (offline-first, isolasi `businessId`,
/// unik case-insensitive per bisnis, dan update atomik referensi produk saat rename/hapus).
class DriftCategoryRepository implements CategoryRepository {
  DriftCategoryRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  void _requireOwner() {
    if (!_session.canManageProducts) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola kategori produk.');
    }
  }

  String _validateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ValidationException({'name': 'Nama kategori wajib diisi.'});
    }
    if (trimmed.length > kMaxCategoryLength) {
      throw ValidationException({'name': 'Kategori maksimal $kMaxCategoryLength karakter.'});
    }
    return trimmed;
  }

  @override
  Stream<List<ProductCategory>> watchCategories() =>
      _db.categoryDao.watchList(_businessId).map((rows) => rows.map(categoryFromRow).toList());

  @override
  Future<ProductCategory> createCategory(String name) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final clean = _validateName(name);
      final existing = await _db.categoryDao.findByName(_businessId, clean);
      if (existing != null) {
        throw const ConflictException('Nama kategori sudah ada di toko ini.');
      }

      final now = clock.now().toUtc();
      final id = _ids.newId();
      await _db.categoryDao.insertRow(
        CategoriesCompanion.insert(id: id, businessId: _businessId, name: clean, createdAt: now, updatedAt: now),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.categoryCreated,
          entityType: 'PRODUCT',
          entityId: id,
          summary: 'Tambah kategori "$clean"',
          createdAt: now,
        ),
      );
      return categoryFromRow((await _db.categoryDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<ProductCategory> renameCategory(String id, String newName) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final existing =
          await _db.categoryDao.getById(_businessId, id) ??
          (throw const NotFoundException('Kategori tidak ditemukan.'));
      final clean = _validateName(newName);
      if (existing.name == clean) return categoryFromRow(existing);
      final dup = await _db.categoryDao.findByName(_businessId, clean, exceptId: id);
      if (dup != null) {
        throw const ConflictException('Nama kategori sudah dipakai kategori lain.');
      }

      final now = clock.now().toUtc();
      await _db.categoryDao.renameRow(_businessId, id, clean, now);
      await _db.categoryDao.updateProductsForRenamedCategory(
        _businessId,
        categoryId: id,
        oldName: existing.name,
        newName: clean,
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.categoryUpdated,
          entityType: 'PRODUCT',
          entityId: id,
          summary: 'Ubah kategori "${existing.name}" menjadi "$clean"',
          createdAt: now,
        ),
      );
      return categoryFromRow((await _db.categoryDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<void> deleteCategory(String id) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final existing =
          await _db.categoryDao.getById(_businessId, id) ??
          (throw const NotFoundException('Kategori tidak ditemukan.'));
      final now = clock.now().toUtc();
      await _db.categoryDao.clearProductsForDeletedCategory(_businessId, categoryId: id, oldName: existing.name);
      await _db.categoryDao.deleteRow(_businessId, id);
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.categoryDeleted,
          entityType: 'PRODUCT',
          entityId: id,
          summary: 'Hapus kategori "${existing.name}"',
          createdAt: now,
        ),
      );
    });
  }
}
