import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/enums.dart';
import '../../domain/repositories/category_repository.dart';
import '../../domain/validation/product_input_validator.dart';
import 'fake_backend.dart';

class InMemoryCategoryRepository implements CategoryRepository {
  InMemoryCategoryRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  String get _businessId => _session().businessId;

  void _requireOwner() {
    if (!_session().canManageProducts) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola kategori produk.');
    }
  }

  String _validateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) throw ValidationException({'name': 'Nama kategori wajib diisi.'});
    if (trimmed.length > kMaxCategoryLength) {
      throw ValidationException({'name': 'Kategori maksimal $kMaxCategoryLength karakter.'});
    }
    return trimmed;
  }

  @override
  Stream<List<ProductCategory>> watchCategories() => _backend.watch(() {
    final list = _backend.categories.where((c) => c.businessId == _businessId).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });

  @override
  Future<ProductCategory> createCategory(String name) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();
    final clean = _validateName(name);
    final dup = _backend.categories.any(
      (c) => c.businessId == _businessId && c.name.toLowerCase() == clean.toLowerCase(),
    );
    if (dup) throw const ConflictException('Nama kategori sudah ada di toko ini.');

    final now = clock.now().toUtc();
    final created = ProductCategory(
      id: _backend.ids.newId(),
      businessId: _businessId,
      name: clean,
      createdAt: now,
      updatedAt: now,
    );
    _backend.categories.add(created);
    _recordAudit(AuditAction.categoryCreated, created.id, 'Tambah kategori "$clean"', now);
    _backend.notify();
    return created;
  }

  @override
  Future<ProductCategory> renameCategory(String id, String newName) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();
    final idx = _backend.categories.indexWhere((c) => c.businessId == _businessId && c.id == id);
    if (idx < 0) throw const NotFoundException('Kategori tidak ditemukan.');
    final existing = _backend.categories[idx];
    final clean = _validateName(newName);
    if (existing.name == clean) return existing;
    final dup = _backend.categories.any(
      (c) => c.businessId == _businessId && c.id != id && c.name.toLowerCase() == clean.toLowerCase(),
    );
    if (dup) throw const ConflictException('Nama kategori sudah dipakai kategori lain.');

    final now = clock.now().toUtc();
    final updated = existing.copyWith(name: clean, updatedAt: now);
    _backend.categories[idx] = updated;
    for (var i = 0; i < _backend.products.length; i++) {
      final p = _backend.products[i];
      if (p.businessId == _businessId &&
          (p.categoryId == id || (p.category?.toLowerCase() == existing.name.toLowerCase()))) {
        _backend.products[i] = p.copyWith(category: clean, categoryId: id);
      }
    }
    _recordAudit(AuditAction.categoryUpdated, id, 'Ubah kategori "${existing.name}" menjadi "$clean"', now);
    _backend.notify();
    return updated;
  }

  @override
  Future<void> deleteCategory(String id) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();
    final idx = _backend.categories.indexWhere((c) => c.businessId == _businessId && c.id == id);
    if (idx < 0) throw const NotFoundException('Kategori tidak ditemukan.');
    final existing = _backend.categories.removeAt(idx);
    for (var i = 0; i < _backend.products.length; i++) {
      final p = _backend.products[i];
      if (p.businessId == _businessId &&
          (p.categoryId == id || (p.category?.toLowerCase() == existing.name.toLowerCase()))) {
        _backend.products[i] = p.copyWith(category: null, categoryId: null);
      }
    }
    _recordAudit(AuditAction.categoryDeleted, id, 'Hapus kategori "${existing.name}"', clock.now().toUtc());
    _backend.notify();
  }

  void _recordAudit(AuditAction action, String id, String summary, DateTime at) {
    final s = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: action,
        entityType: 'PRODUCT',
        entityId: id,
        summary: summary,
        createdAt: at,
      ),
    );
  }
}
