import 'dart:async';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/audit_log.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/super_admin_models.dart';
import 'package:stokflow/domain/repositories/super_admin_repository.dart';

/// Implementasi [SuperAdminRepository] berbasis Drift SQLite (PRD Fase 3: FR-27..FR-34).
/// Wajib menegakkan `role == SUPER_ADMIN` dan aturan cascade bisnis-akun (Aturan Bisnis 6).
class DriftSuperAdminRepository implements SuperAdminRepository {
  DriftSuperAdminRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  void _requireSuperAdmin() {
    if (!_session.isSuperAdmin) {
      throw const ForbiddenException('Hanya Super Admin yang dapat mengakses Konsol Platform.');
    }
  }

  static String? _cleanOpt(String? raw) {
    final t = raw?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  @override
  Stream<PlatformStats> watchDashboardStats() {
    _requireSuperAdmin();
    return _combineLatest2(
      _db.superAdminDao.watchAllBusinesses(),
      _db.superAdminDao.watchAllAccounts(),
      (bizRows, accRows) => PlatformStats(
        totalBusinesses: bizRows.length,
        activeBusinesses: bizRows.where((b) => b.status == BusinessStatus.active).length,
        inactiveBusinesses: bizRows.where((b) => b.status != BusinessStatus.active).length,
        totalAccounts: accRows.length,
        activeAccounts: accRows.where((a) => a.status == StaffStatus.active).length,
        inactiveAccounts: accRows.where((a) => a.status != StaffStatus.active).length,
      ),
    );
  }

  @override
  Stream<List<PlatformBusiness>> watchBusinesses() {
    _requireSuperAdmin();
    return _combineLatest2(_db.superAdminDao.watchAllBusinesses(), _db.superAdminDao.watchAllAccounts(), (
      bizRows,
      accRows,
    ) {
      final counts = <String, int>{};
      for (final acc in accRows) {
        final bid = acc.businessId;
        if (bid != null) counts[bid] = (counts[bid] ?? 0) + 1;
      }
      return [
        for (final b in bizRows)
          PlatformBusiness(
            id: b.id,
            code: b.code,
            name: b.name,
            businessType: b.businessType,
            address: b.address,
            status: b.status,
            deactivatedAt: b.deactivatedAt?.toUtc(),
            deactivatedBy: b.deactivatedBy,
            deactivationReason: b.deactivationReason,
            accountCount: counts[b.id] ?? 0,
            updatedAt: b.updatedAt.toUtc(),
          ),
      ];
    });
  }

  @override
  Future<PlatformBusiness> setBusinessStatus(String businessId, BusinessStatus status, {String? reason}) {
    return _db.transaction(() async {
      _requireSuperAdmin();
      final existing =
          await _db.superAdminDao.getBusinessById(businessId) ??
          (throw const NotFoundException('Bisnis tidak ditemukan.'));
      final now = clock.now().toUtc();
      final isDeactivating = status != BusinessStatus.active;
      final cleanReason = _cleanOpt(reason);

      await _db.superAdminDao.updateBusiness(
        businessId,
        BusinessesCompanion(
          status: Value(status),
          deactivatedAt: Value(isDeactivating ? now : null),
          deactivatedBy: Value(isDeactivating ? _session.userId : null),
          deactivationReason: Value(isDeactivating ? cleanReason : null),
          updatedAt: Value(now),
        ),
      );

      if (isDeactivating) {
        await _db.superAdminDao.deactivateAccountsForBusiness(businessId, now);
      } else {
        await _db.superAdminDao.reactivateAccountsForBusiness(businessId, now);
      }

      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: isDeactivating ? AuditAction.businessDeactivated : AuditAction.businessActivated,
          entityType: 'BUSINESS',
          entityId: businessId,
          summary: isDeactivating
              ? 'Nonaktifkan bisnis ${existing.name} (${existing.code})${cleanReason != null ? ' · $cleanReason' : ''}'
              : 'Aktifkan kembali bisnis ${existing.name} (${existing.code})',
          createdAt: now,
        ),
      );

      final updated = (await _db.superAdminDao.getBusinessById(businessId))!;
      final accounts = await _db.superAdminDao.watchAllAccounts(businessId: businessId).first;
      return PlatformBusiness(
        id: updated.id,
        code: updated.code,
        name: updated.name,
        businessType: updated.businessType,
        address: updated.address,
        status: updated.status,
        deactivatedAt: updated.deactivatedAt?.toUtc(),
        deactivatedBy: updated.deactivatedBy,
        deactivationReason: updated.deactivationReason,
        accountCount: accounts.length,
        updatedAt: updated.updatedAt.toUtc(),
      );
    });
  }

  @override
  Stream<List<PlatformAccount>> watchAccounts({String? businessId}) {
    _requireSuperAdmin();
    return _combineLatest2(
      _db.superAdminDao.watchAllAccounts(businessId: businessId),
      _db.superAdminDao.watchAllBusinesses(),
      (accRows, bizRows) {
        final bizMap = {for (final b in bizRows) b.id: b};
        return [
          for (final a in accRows)
            PlatformAccount(
              id: a.id,
              businessId: a.businessId,
              businessCode: a.businessId != null ? bizMap[a.businessId!]?.code : null,
              businessName: a.businessId != null ? bizMap[a.businessId!]?.name : null,
              name: a.name,
              email: a.email,
              phone: a.phone,
              role: a.role,
              status: a.status,
              inactiveReason: a.inactiveReason,
              statusChangedAt: a.statusChangedAt.toUtc(),
            ),
        ];
      },
    );
  }

  @override
  Future<PlatformAccount> updateAccount(
    String accountId, {
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  }) {
    return _db.transaction(() async {
      _requireSuperAdmin();
      final existing =
          await _db.superAdminDao.getAccountById(accountId) ?? (throw const NotFoundException('Akun tidak ditemukan.'));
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
      final nextReason = status == StaffStatus.active
          ? null
          : (statusChanged ? InactiveReason.manual : (existing.inactiveReason ?? InactiveReason.manual));

      await _db.superAdminDao.updateAccount(
        accountId,
        PlatformAccountsCompanion(
          name: Value(cleanName),
          email: Value(cleanEmail),
          phone: Value(cleanPhone),
          status: Value(status),
          inactiveReason: Value(nextReason),
          statusChangedAt: Value(statusChanged ? now : existing.statusChangedAt),
          updatedAt: Value(now),
        ),
      );

      final targetBizId = existing.businessId ?? _session.businessId;
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: targetBizId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.accountUpdated,
          entityType: 'ACCOUNT',
          entityId: accountId,
          summary: 'Ubah akun "$cleanName" (status: ${status.label})',
          createdAt: now,
        ),
      );

      final updated = (await _db.superAdminDao.getAccountById(accountId))!;
      final biz = updated.businessId != null ? await _db.superAdminDao.getBusinessById(updated.businessId!) : null;
      return PlatformAccount(
        id: updated.id,
        businessId: updated.businessId,
        businessCode: biz?.code,
        businessName: biz?.name,
        name: updated.name,
        email: updated.email,
        phone: updated.phone,
        role: updated.role,
        status: updated.status,
        inactiveReason: updated.inactiveReason,
        statusChangedAt: updated.statusChangedAt.toUtc(),
      );
    });
  }

  @override
  Stream<List<AuditLog>> watchPlatformAuditLogs({AuditAction? action, String? businessId, int limit = 200}) {
    _requireSuperAdmin();
    return _db.superAdminDao
        .watchPlatformLogs(action: action, businessId: businessId, limit: limit)
        .map((rows) => rows.map(auditLogFromRow).toList());
  }
}

Stream<R> _combineLatest2<A, B, R>(Stream<A> streamA, Stream<B> streamB, R Function(A a, B b) combine) {
  late StreamController<R> controller;
  StreamSubscription<A>? subA;
  StreamSubscription<B>? subB;
  A? latestA;
  B? latestB;
  var hasA = false;
  var hasB = false;

  void emitIfReady() {
    if (hasA && hasB && !controller.isClosed) {
      controller.add(combine(latestA as A, latestB as B));
    }
  }

  controller = StreamController<R>(
    onListen: () {
      subA = streamA.listen((a) {
        latestA = a;
        hasA = true;
        emitIfReady();
      }, onError: controller.addError);
      subB = streamB.listen((b) {
        latestB = b;
        hasB = true;
        emitIfReady();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await subA?.cancel();
      await subB?.cancel();
    },
  );
  return controller.stream;
}
