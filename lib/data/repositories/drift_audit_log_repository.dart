import 'package:clock/clock.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/core/utils/uuid_generator.dart';
import 'package:stokflow/data/models/row_mappers.dart';
import 'package:stokflow/domain/entities/audit_log.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/repositories/audit_log_repository.dart';

/// AuditLogRepository di atas Drift, terikat ke satu sesi (bisnis).
class DriftAuditLogRepository implements AuditLogRepository {
  DriftAuditLogRepository(this._db, this._session, {this._ids = const UuidV4Generator()});

  final AppDatabase _db;
  final AuthSession _session;
  final IdGenerator _ids;

  @override
  Stream<List<AuditLog>> watchLogs({AuditAction? action, int limit = 100}) => _db.auditLogDao
      .watchList(_session.businessId, action: action, limit: limit)
      .map((rows) => rows.map(auditLogFromRow).toList());

  @override
  Future<void> record({
    required AuditAction action,
    required String entityType,
    required String entityId,
    required String summary,
  }) => _db.auditLogDao.insertRow(
    AuditLogsCompanion.insert(
      id: _ids.newId(),
      businessId: _session.businessId,
      actorId: _session.userId,
      actorName: _session.userName,
      actorRole: _session.role,
      action: action,
      entityType: entityType,
      entityId: entityId,
      summary: summary,
      createdAt: clock.now().toUtc(),
    ),
  );
}
