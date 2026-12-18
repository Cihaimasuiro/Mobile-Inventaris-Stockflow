import '../entities/audit_log.dart';
import '../entities/enums.dart';

/// Repository jejak audit aktivitas bisnis (terisolasi per `businessId`).
abstract interface class AuditLogRepository {
  /// Daftar log terbaru dulu, opsional difilter berdasarkan [action].
  Stream<List<AuditLog>> watchLogs({AuditAction? action, int limit = 100});

  /// Catat aktivitas penting untuk bisnis aktif.
  Future<void> record({
    required AuditAction action,
    required String entityType,
    required String entityId,
    required String summary,
  });
}
