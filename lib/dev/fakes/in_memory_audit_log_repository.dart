import 'package:clock/clock.dart';

import '../../domain/entities/audit_log.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/enums.dart';
import '../../domain/repositories/audit_log_repository.dart';
import 'fake_backend.dart';

/// Fake AuditLogRepository in-memory (paritas perilaku dengan DriftAuditLogRepository).
class InMemoryAuditLogRepository implements AuditLogRepository {
  InMemoryAuditLogRepository(this._backend, this._session);

  final FakeBackend _backend;
  final AuthSession Function() _session;

  @override
  Stream<List<AuditLog>> watchLogs({AuditAction? action, int limit = 100}) => _backend.watch(() {
    final businessId = _session().businessId;
    final indexed =
        <(int, AuditLog)>[
          for (var i = 0; i < _backend.auditLogs.length; i++)
            if (_backend.auditLogs[i].businessId == businessId &&
                (action == null || _backend.auditLogs[i].action == action))
              (i, _backend.auditLogs[i]),
        ]..sort((a, b) {
          final byAt = b.$2.createdAt.compareTo(a.$2.createdAt);
          return byAt != 0 ? byAt : b.$1.compareTo(a.$1);
        });
    return [for (final e in indexed.take(limit)) e.$2];
  });

  @override
  Future<void> record({
    required AuditAction action,
    required String entityType,
    required String entityId,
    required String summary,
  }) async {
    final session = _session();
    _backend.auditLogs.add(
      AuditLog(
        id: _backend.ids.newId(),
        businessId: session.businessId,
        actorId: session.userId,
        actorName: session.userName,
        actorRole: session.role,
        action: action,
        entityType: entityType,
        entityId: entityId,
        summary: summary,
        createdAt: clock.now().toUtc(),
      ),
    );
    _backend.notify();
  }
}
