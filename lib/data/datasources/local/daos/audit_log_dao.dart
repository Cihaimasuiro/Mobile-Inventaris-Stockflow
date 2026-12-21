import 'package:drift/drift.dart';
import 'package:stokflow/core/storage/app_database.dart';
import 'package:stokflow/domain/entities/enums.dart';

import '../tables/audit_logs.dart';

part 'audit_log_dao.g.dart';

/// Semua method WAJIB menerima `businessId` sebagai parameter pertama (isolasi multi-bisnis).
@DriftAccessor(tables: [AuditLogs])
class AuditLogDao extends DatabaseAccessor<AppDatabase> with _$AuditLogDaoMixin {
  AuditLogDao(super.attachedDatabase);

  Stream<List<AuditLogRow>> watchList(String businessId, {AuditAction? action, int limit = 100}) {
    final q = select(auditLogs)..where((a) => a.businessId.equals(businessId));
    if (action != null) q.where((a) => a.action.equalsValue(action));
    q
      ..orderBy([
        (a) => OrderingTerm.desc(a.createdAt),
        (a) => OrderingTerm.desc(const CustomExpression<int>('audit_logs.rowid')),
      ])
      ..limit(limit);
    return q.watch();
  }

  Future<void> insertRow(AuditLogsCompanion row) => into(auditLogs).insert(row);
}
