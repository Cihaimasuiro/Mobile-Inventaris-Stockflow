import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/staff_member.dart';
import 'package:stokflow/domain/repositories/staff_repository.dart';

import 'business_guard.dart';

bool _isValidStaffIdentifier(String raw) {
  final v = raw.trim();
  if (v.contains('@')) return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v);
  return RegExp(r'^\d{9,15}$').hasMatch(v.replaceAll(RegExp(r'[\s\-+]'), ''));
}

/// Implementasi [StaffRepository] berbasis Drift SQLite (offline-first, isolasi `businessId`,
/// RBAC khusus Owner, dan pencatatan audit log atomik).
class DriftStaffRepository implements StaffRepository {
  DriftStaffRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  void _requireOwner() {
    if (!_session.canManageStaff) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola akun staf.');
    }
  }

  @override
  Stream<List<StaffMember>> watchStaff({bool includeInactive = true}) => _db.staffDao
      .watchList(_businessId, includeInactive: includeInactive)
      .map((rows) => rows.map(staffMemberFromRow).toList());

  @override
  Future<StaffMember> createStaff({required String name, required String identifier, bool canViewCostPrice = false}) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);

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

      if (await _db.staffDao.isIdentifierTaken(_businessId, trimmedId.toLowerCase())) {
        throw const ConflictException('Email atau nomor HP staf sudah terdaftar di toko ini.');
      }

      final now = clock.now().toUtc();
      final id = _ids.newId();
      await _db.staffDao.insertRow(
        StaffMembersCompanion.insert(
          id: id,
          businessId: _businessId,
          name: trimmedName,
          identifier: trimmedId,
          role: UserRole.staff,
          status: StaffStatus.active,
          canViewCostPrice: Value(canViewCostPrice),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.staffCreated,
          entityType: 'STAFF',
          entityId: id,
          summary: 'Tambah staf "$trimmedName" ($trimmedId)',
          createdAt: now,
        ),
      );
      return staffMemberFromRow((await _db.staffDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<StaffMember> setStatus(String id, StaffStatus status) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);

      final existing =
          await _db.staffDao.getById(_businessId, id) ?? (throw const NotFoundException('Data staf tidak ditemukan.'));
      if (existing.status == status) return staffMemberFromRow(existing);

      final now = clock.now().toUtc();
      await _db.staffDao.updateStatus(_businessId, id, status, now);
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.staffStatusChanged,
          entityType: 'STAFF',
          entityId: id,
          summary: '${status == StaffStatus.active ? 'Aktifkan' : 'Nonaktifkan'} staf "${existing.name}"',
          createdAt: now,
        ),
      );
      return staffMemberFromRow((await _db.staffDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<StaffMember> setCanViewCostPrice(String id, bool canViewCostPrice) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);

      final existing =
          await _db.staffDao.getById(_businessId, id) ?? (throw const NotFoundException('Data staf tidak ditemukan.'));
      if (existing.canViewCostPrice == canViewCostPrice) return staffMemberFromRow(existing);

      final now = clock.now().toUtc();
      await _db.staffDao.updateCanViewCostPrice(_businessId, id, canViewCostPrice, now);
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.staffPermissionChanged,
          entityType: 'STAFF',
          entityId: id,
          summary: '${canViewCostPrice ? 'Izinkan' : 'Batasi'} lihat harga modal untuk "${existing.name}"',
          createdAt: now,
        ),
      );
      return staffMemberFromRow((await _db.staffDao.getById(_businessId, id))!);
    });
  }
}
