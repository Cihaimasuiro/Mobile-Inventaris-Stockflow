import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/supplier.dart';
import 'package:stokflow/domain/repositories/supplier_repository.dart';

import 'business_guard.dart';

/// Implementasi [SupplierRepository] berbasis Drift SQLite (offline-first, isolasi `businessId`, khusus Owner).
class DriftSupplierRepository implements SupplierRepository {
  DriftSupplierRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  String get _businessId => _session.businessId;

  void _requireOwner() {
    if (!_session.canManageSuppliers) {
      throw const ForbiddenException('Hanya Owner yang dapat mengelola data supplier.');
    }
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
  Stream<List<Supplier>> watchSuppliers({bool includeArchived = false}) => _db.supplierDao
      .watchList(_businessId, includeArchived: includeArchived)
      .map((rows) => rows.map(supplierFromRow).toList());

  @override
  Future<Supplier> createSupplier({required String name, String? phone, String? address, String? notes}) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final cleanName = _validateName(name);
      final existing = await _db.supplierDao.findByName(_businessId, cleanName);
      if (existing != null) {
        throw const ConflictException('Nama supplier sudah terdaftar di toko ini.');
      }

      final now = clock.now().toUtc();
      final id = _ids.newId();
      await _db.supplierDao.insertRow(
        SuppliersCompanion.insert(
          id: id,
          businessId: _businessId,
          name: cleanName,
          phone: Value(_cleanOpt(phone)),
          address: Value(_cleanOpt(address)),
          notes: Value(_cleanOpt(notes)),
          status: SupplierStatus.active,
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
          action: AuditAction.supplierCreated,
          entityType: 'SUPPLIER',
          entityId: id,
          summary: 'Tambah supplier "$cleanName"',
          createdAt: now,
        ),
      );
      return supplierFromRow((await _db.supplierDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<Supplier> updateSupplier(String id, {required String name, String? phone, String? address, String? notes}) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final current =
          await _db.supplierDao.getById(_businessId, id) ??
          (throw const NotFoundException('Supplier tidak ditemukan.'));
      final cleanName = _validateName(name);
      final dup = await _db.supplierDao.findByName(_businessId, cleanName, exceptId: id);
      if (dup != null) {
        throw const ConflictException('Nama supplier sudah dipakai supplier lain.');
      }

      final now = clock.now().toUtc();
      await _db.supplierDao.updateRow(
        _businessId,
        id,
        SuppliersCompanion(
          name: Value(cleanName),
          phone: Value(_cleanOpt(phone)),
          address: Value(_cleanOpt(address)),
          notes: Value(_cleanOpt(notes)),
          updatedAt: Value(now),
        ),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.supplierUpdated,
          entityType: 'SUPPLIER',
          entityId: id,
          summary: 'Ubah supplier "${current.name}" -> "$cleanName"',
          createdAt: now,
        ),
      );
      return supplierFromRow((await _db.supplierDao.getById(_businessId, id))!);
    });
  }

  @override
  Future<Supplier> setStatus(String id, SupplierStatus status) {
    return _db.transaction(() async {
      _requireOwner();
      await requireActiveBusiness(_db, _businessId);
      final current =
          await _db.supplierDao.getById(_businessId, id) ??
          (throw const NotFoundException('Supplier tidak ditemukan.'));
      if (current.status == status) return supplierFromRow(current);

      final now = clock.now().toUtc();
      await _db.supplierDao.updateRow(
        _businessId,
        id,
        SuppliersCompanion(status: Value(status), updatedAt: Value(now)),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _ids.newId(),
          businessId: _businessId,
          actorId: _session.userId,
          actorName: _session.userName,
          actorRole: _session.role,
          action: AuditAction.supplierStatusChanged,
          entityType: 'SUPPLIER',
          entityId: id,
          summary: '${status == SupplierStatus.active ? 'Aktifkan' : 'Arsipkan'} supplier "${current.name}"',
          createdAt: now,
        ),
      );
      return supplierFromRow((await _db.supplierDao.getById(_businessId, id))!);
    });
  }
}
