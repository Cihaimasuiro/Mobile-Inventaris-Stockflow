import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/staff_member.dart';
import '../../domain/repositories/staff_repository.dart';
import 'fake_backend.dart';

bool _isValidStaffIdentifier(String raw) {
  final v = raw.trim();
  if (v.contains('@')) return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v);
  return RegExp(r'^\d{9,15}$').hasMatch(v.replaceAll(RegExp(r'[\s\-+]'), ''));
}

class InMemoryStaffRepository implements StaffRepository {
  InMemoryStaffRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  String get _businessId => _session().businessId;

  void _requireOwner() {
    if (!_session().canManageStaff) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola akun staf.');
    }
  }

  @override
  Stream<List<StaffMember>> watchStaff({bool includeInactive = true}) => _backend.watch(() {
    final list =
        _backend.staffMembers.where((s) => s.businessId == _businessId && (includeInactive || s.isActive)).toList()
          ..sort((a, b) {
            final byStatus = a.status.wire.compareTo(b.status.wire);
            if (byStatus != 0) return byStatus;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
    return list;
  });

  @override
  Future<StaffMember> createStaff({
    required String name,
    required String identifier,
    bool canViewCostPrice = false,
  }) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();

    final trimmedName = name.trim();
    final trimmedId = identifier.trim();
    final errors = <String, String>{
      if (trimmedName.isEmpty)
        'name': 'Nama staf wajib diisi.'
      else if (trimmedName.length > 100)
        'name': 'Nama staf maksimal 100 karakter.',
      if (trimmedId.isEmpty)
        'identifier': 'Email atau nomor HP staf wajib diisi.'
      else if (!_isValidStaffIdentifier(trimmedId))
        'identifier': 'Masukkan email atau nomor HP yang valid.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final taken = _backend.staffMembers.any(
      (s) => s.businessId == _businessId && s.identifier.toLowerCase() == trimmedId.toLowerCase(),
    );
    if (taken) throw const ConflictException('Email atau nomor HP staf sudah terdaftar di toko ini.');

    final now = clock.now().toUtc();
    final member = StaffMember(
      id: _backend.ids.newId(),
      businessId: _businessId,
      name: trimmedName,
      identifier: trimmedId,
      role: UserRole.staff,
      status: StaffStatus.active,
      canViewCostPrice: canViewCostPrice,
      createdAt: now,
      updatedAt: now,
    );
    _backend.staffMembers.add(member);
    final session = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: session.businessId,
        actorId: session.userId,
        actorName: session.userName,
        actorRole: session.role,
        action: AuditAction.staffCreated,
        entityType: 'STAFF',
        entityId: member.id,
        summary: 'Tambah staf "$trimmedName" ($trimmedId)',
        createdAt: now,
      ),
    );
    _backend.notify();
    return member;
  }

  @override
  Future<StaffMember> setStatus(String id, StaffStatus status) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();

    final idx = _backend.staffMembers.indexWhere((s) => s.businessId == _businessId && s.id == id);
    if (idx < 0) throw const NotFoundException('Data staf tidak ditemukan.');
    final existing = _backend.staffMembers[idx];
    if (existing.status == status) return existing;

    final now = clock.now().toUtc();
    final updated = existing.copyWith(status: status, updatedAt: now);
    _backend.staffMembers[idx] = updated;
    final session = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: session.businessId,
        actorId: session.userId,
        actorName: session.userName,
        actorRole: session.role,
        action: AuditAction.staffStatusChanged,
        entityType: 'STAFF',
        entityId: id,
        summary: '${status == StaffStatus.active ? 'Aktifkan' : 'Nonaktifkan'} staf "${existing.name}"',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }

  @override
  Future<StaffMember> setCanViewCostPrice(String id, bool canViewCostPrice) async {
    _requireOwner();
    if (_backend.statusOf(_businessId) != BusinessStatus.active) throw const BusinessInactiveException();

    final idx = _backend.staffMembers.indexWhere((s) => s.businessId == _businessId && s.id == id);
    if (idx < 0) throw const NotFoundException('Data staf tidak ditemukan.');
    final existing = _backend.staffMembers[idx];
    if (existing.canViewCostPrice == canViewCostPrice) return existing;

    final now = clock.now().toUtc();
    final updated = existing.copyWith(canViewCostPrice: canViewCostPrice, updatedAt: now);
    _backend.staffMembers[idx] = updated;
    final session = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: session.businessId,
        actorId: session.userId,
        actorName: session.userName,
        actorRole: session.role,
        action: AuditAction.staffPermissionChanged,
        entityType: 'STAFF',
        entityId: id,
        summary: '${canViewCostPrice ? 'Izinkan' : 'Batasi'} lihat harga modal untuk "${existing.name}"',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }
}
