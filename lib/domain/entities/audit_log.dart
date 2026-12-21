import 'enums.dart';

/// Catatan jejak audit aktivitas bisnis (PRD Fase 2: `audit_logs`).
/// Selalu terisolasi per `businessId`.
class AuditLog {
  const AuditLog({
    required this.id,
    required this.businessId,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.action,
    required this.entityType,
    required this.entityId,
    required this.summary,
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String actorId;
  final String actorName;
  final UserRole actorRole;
  final AuditAction action;

  /// Mis. `PRODUCT`, `TRANSACTION`, `REPORT`.
  final String entityType;
  final String entityId;

  /// Ringkasan bahasa Indonesia siap tampil, bebas token/PII.
  final String summary;
  final DateTime createdAt;

  @override
  String toString() => 'AuditLog($id, ${action.wire}, $summary)';
}
