import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/supplier.dart';
import '../../domain/repositories/supplier_repository.dart';
import 'fake_backend.dart';

class InMemorySupplierRepository implements SupplierRepository {
  InMemorySupplierRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  AuthSession _requireOwner() {
    final s = _session();
    if (!s.canManageSuppliers) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola data supplier.');
    }
    if (_backend.statusOf(s.businessId) != BusinessStatus.active) {
      throw const BusinessInactiveException();
    }
    return s;
  }

  static String? _cleanOpt(String? raw) {
    final t = raw?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static String _validateName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) throw ValidationException({'name': 'Nama supplier wajib diisi.'});
    if (trimmed.length > 120) throw ValidationException({'name': 'Nama supplier maksimal 120 karakter.'});
    return trimmed;
  }

  @override
  Stream<List<Supplier>> watchSuppliers({bool includeArchived = false}) => _backend.watch(() {
    final bizId = _session().businessId;
    final list =
        [
          for (final s in _backend.suppliers)
            if (s.businessId == bizId && (includeArchived || s.isActive)) s,
        ]..sort((a, b) {
          final byStatus = a.status.wire.compareTo(b.status.wire);
          return byStatus != 0 ? byStatus : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    return list;
  });

  @override
  Future<Supplier> createSupplier({required String name, String? phone, String? address, String? notes}) async {
    final s = _requireOwner();
    final cleanName = _validateName(name);
    final dup = _backend.suppliers.any(
      (x) => x.businessId == s.businessId && x.name.toLowerCase() == cleanName.toLowerCase(),
    );
    if (dup) throw const ConflictException('Nama supplier sudah terdaftar di toko ini.');

    final now = clock.now().toUtc();
    final created = Supplier(
      id: _backend.ids.newId(),
      businessId: s.businessId,
      name: cleanName,
      phone: _cleanOpt(phone),
      address: _cleanOpt(address),
      notes: _cleanOpt(notes),
      status: SupplierStatus.active,
      createdAt: now,
      updatedAt: now,
    );
    _backend.suppliers.add(created);
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.supplierCreated,
        entityType: 'SUPPLIER',
        entityId: created.id,
        summary: 'Tambah supplier "$cleanName"',
        createdAt: now,
      ),
    );
    _backend.notify();
    return created;
  }

  @override
  Future<Supplier> updateSupplier(
    String id, {
    required String name,
    String? phone,
    String? address,
    String? notes,
  }) async {
    final s = _requireOwner();
    final idx = _backend.suppliers.indexWhere((x) => x.businessId == s.businessId && x.id == id);
    if (idx == -1) throw const NotFoundException('Supplier tidak ditemukan.');
    final cleanName = _validateName(name);
    final dup = _backend.suppliers.any(
      (x) => x.businessId == s.businessId && x.id != id && x.name.toLowerCase() == cleanName.toLowerCase(),
    );
    if (dup) throw const ConflictException('Nama supplier sudah dipakai supplier lain.');

    final now = clock.now().toUtc();
    final current = _backend.suppliers[idx];
    final updated = Supplier(
      id: current.id,
      businessId: current.businessId,
      name: cleanName,
      phone: _cleanOpt(phone),
      address: _cleanOpt(address),
      notes: _cleanOpt(notes),
      status: current.status,
      createdAt: current.createdAt,
      updatedAt: now,
    );
    _backend.suppliers[idx] = updated;
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.supplierUpdated,
        entityType: 'SUPPLIER',
        entityId: id,
        summary: 'Ubah supplier "${current.name}" -> "$cleanName"',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }

  @override
  Future<Supplier> setStatus(String id, SupplierStatus status) async {
    final s = _requireOwner();
    final idx = _backend.suppliers.indexWhere((x) => x.businessId == s.businessId && x.id == id);
    if (idx == -1) throw const NotFoundException('Supplier tidak ditemukan.');
    final current = _backend.suppliers[idx];
    if (current.status == status) return current;
    final now = clock.now().toUtc();
    final updated = current.copyWith(status: status, updatedAt: now);
    _backend.suppliers[idx] = updated;
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.supplierStatusChanged,
        entityType: 'SUPPLIER',
        entityId: id,
        summary: '${status == SupplierStatus.active ? 'Aktifkan' : 'Arsipkan'} supplier "${current.name}"',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }
}
