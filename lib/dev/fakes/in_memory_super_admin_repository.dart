import 'package:clock/clock.dart';

import '../../core/errors/app_exception.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/entities/super_admin_models.dart';
import '../../domain/repositories/super_admin_repository.dart';
import 'fake_backend.dart';

class InMemorySuperAdminRepository implements SuperAdminRepository {
  InMemorySuperAdminRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  AuthSession _requireSuperAdmin() {
    final s = _session();
    if (!s.isSuperAdmin) {
      throw const ForbiddenException('Hanya Super Admin yang dapat mengakses Konsol Platform.');
    }
    return s;
  }

  static String? _cleanOpt(String? raw) {
    final t = raw?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  @override
  Stream<PlatformStats> watchDashboardStats() {
    _requireSuperAdmin();
    return _backend.watch(() {
      final biz = _backend.platformBusinesses;
      final acc = _backend.platformAccounts;
      return PlatformStats(
        totalBusinesses: biz.length,
        activeBusinesses: biz.where((b) => b.isActive).length,
        inactiveBusinesses: biz.where((b) => !b.isActive).length,
        totalAccounts: acc.length,
        activeAccounts: acc.where((a) => a.isActive).length,
        inactiveAccounts: acc.where((a) => !a.isActive).length,
      );
    });
  }

  @override
  Stream<List<PlatformBusiness>> watchBusinesses() {
    _requireSuperAdmin();
    return _backend.watch(() {
      final list = List<PlatformBusiness>.of(_backend.platformBusinesses)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  @override
  Future<PlatformBusiness> setBusinessStatus(String businessId, BusinessStatus status, {String? reason}) async {
    final s = _requireSuperAdmin();
    final idx = _backend.platformBusinesses.indexWhere((b) => b.id == businessId);
    if (idx == -1) throw const NotFoundException('Bisnis tidak ditemukan.');
    final existing = _backend.platformBusinesses[idx];
    final now = clock.now().toUtc();
    final isDeactivating = status != BusinessStatus.active;
    final cleanReason = _cleanOpt(reason);

    for (var i = 0; i < _backend.platformAccounts.length; i++) {
      final a = _backend.platformAccounts[i];
      if (a.businessId != businessId) continue;
      if (isDeactivating && a.status == StaffStatus.active) {
        _backend.platformAccounts[i] = a.copyWith(
          status: StaffStatus.inactive,
          inactiveReason: InactiveReason.businessInactive,
          statusChangedAt: now,
        );
      } else if (!isDeactivating &&
          a.status == StaffStatus.inactive &&
          a.inactiveReason == InactiveReason.businessInactive) {
        _backend.platformAccounts[i] = a.copyWith(
          status: StaffStatus.active,
          clearInactiveReason: true,
          statusChangedAt: now,
        );
      }
    }

    final updated = PlatformBusiness(
      id: existing.id,
      code: existing.code,
      name: existing.name,
      businessType: existing.businessType,
      address: existing.address,
      status: status,
      deactivatedAt: isDeactivating ? now : null,
      deactivatedBy: isDeactivating ? s.userId : null,
      deactivationReason: isDeactivating ? cleanReason : null,
      accountCount: _backend.platformAccounts.where((a) => a.businessId == businessId).length,
      updatedAt: now,
    );
    _backend.platformBusinesses[idx] = updated;
    _backend.setBusinessStatus(businessId, status);
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: isDeactivating ? AuditAction.businessDeactivated : AuditAction.businessActivated,
        entityType: 'BUSINESS',
        entityId: businessId,
        summary: isDeactivating
            ? 'Nonaktifkan bisnis ${existing.name} (${existing.code})${cleanReason != null ? ' · $cleanReason' : ''}'
            : 'Aktifkan kembali bisnis ${existing.name} (${existing.code})',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }

  @override
  Stream<List<PlatformAccount>> watchAccounts({String? businessId}) {
    _requireSuperAdmin();
    return _backend.watch(() {
      final list = [
        for (final a in _backend.platformAccounts)
          if (businessId == null || businessId.isEmpty || a.businessId == businessId) a,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  @override
  Future<PlatformAccount> updateAccount(
    String accountId, {
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  }) async {
    final s = _requireSuperAdmin();
    final idx = _backend.platformAccounts.indexWhere((a) => a.id == accountId);
    if (idx == -1) throw const NotFoundException('Akun tidak ditemukan.');
    final existing = _backend.platformAccounts[idx];
    final cleanName = name.trim();
    final cleanEmail = _cleanOpt(email);
    final cleanPhone = _cleanOpt(phone);
    final errors = <String, String>{
      if (cleanName.isEmpty) 'name': 'Nama akun wajib diisi.',
      if (cleanEmail == null && cleanPhone == null) 'email': 'Minimal email atau nomor HP wajib diisi.',
    };
    if (errors.isNotEmpty) throw ValidationException(errors);

    final now = clock.now().toUtc();
    final statusChanged = existing.status != status;
    final updated = existing.copyWith(
      name: cleanName,
      email: cleanEmail,
      phone: cleanPhone,
      status: status,
      clearInactiveReason: status == StaffStatus.active,
      inactiveReason: status == StaffStatus.active
          ? null
          : (statusChanged ? InactiveReason.manual : (existing.inactiveReason ?? InactiveReason.manual)),
      statusChangedAt: statusChanged ? now : existing.statusChangedAt,
    );
    _backend.platformAccounts[idx] = updated;
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: existing.businessId ?? s.businessId,
        actorId: s.userId,
        actorName: s.userName,
        actorRole: s.role,
        action: AuditAction.accountUpdated,
        entityType: 'ACCOUNT',
        entityId: accountId,
        summary: 'Ubah akun "$cleanName" (status: ${status.label})',
        createdAt: now,
      ),
    );
    _backend.notify();
    return updated;
  }

  @override
  Stream<List<AuditLog>> watchPlatformAuditLogs({AuditAction? action, String? businessId, int limit = 200}) {
    _requireSuperAdmin();
    return _backend.watch(() {
      final list = [
        for (final log in _backend.auditLogs)
          if ((action == null || log.action == action) &&
              (businessId == null || businessId.isEmpty || log.businessId == businessId))
            log,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list.take(limit).toList();
    });
  }
}
