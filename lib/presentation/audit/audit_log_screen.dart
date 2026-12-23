import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/audit_log.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';

enum _AuditCategoryFilter { all, products, transactions, reports }

final _auditLogsProvider = StreamProvider.autoDispose<List<AuditLog>>(
  (ref) => ref.watch(auditLogRepositoryProvider).watchLogs(limit: 200),
);

/// Layar 10 (Fase 2): Jejak Audit Aktivitas (`audit_logs`, PRD Bagian 21).
/// Khusus Pemilik (`OWNER`).
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  _AuditCategoryFilter _filter = _AuditCategoryFilter.all;

  bool _matches(AuditLog log) => switch (_filter) {
    _AuditCategoryFilter.all => true,
    _AuditCategoryFilter.products => log.entityType == 'PRODUCT',
    _AuditCategoryFilter.transactions => log.entityType == 'TRANSACTION',
    _AuditCategoryFilter.reports => log.entityType == 'REPORT',
  };

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canViewAuditLogs) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Jejak Audit'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('audit-restricted'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 36, color: AppColors.muted),
                SizedBox(height: 10),
                Text(
                  'Akses Khusus Pemilik',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                SizedBox(height: 6),
                Text(
                  'Jejak audit aktivitas toko hanya dapat dilihat oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final logsAsync = ref.watch(_auditLogsProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Jejak Audit Aktivitas'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: AppColors.white,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final option in [
                  (filter: _AuditCategoryFilter.all, key: const Key('audit-filter-all'), label: 'Semua'),
                  (filter: _AuditCategoryFilter.products, key: const Key('audit-filter-products'), label: 'Produk'),
                  (
                    filter: _AuditCategoryFilter.transactions,
                    key: const Key('audit-filter-transactions'),
                    label: 'Transaksi',
                  ),
                  (filter: _AuditCategoryFilter.reports, key: const Key('audit-filter-reports'), label: 'Laporan'),
                ])
                  ChoiceChip(
                    key: option.key,
                    label: Text(option.label),
                    selected: _filter == option.filter,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: AppColors.primaryDark,
                    backgroundColor: AppColors.white,
                    side: BorderSide(color: _filter == option.filter ? AppColors.primaryDark : AppColors.lineStrong),
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _filter == option.filter ? FontWeight.w700 : FontWeight.w600,
                      color: _filter == option.filter ? AppColors.white : AppColors.inkSoft,
                    ),
                    onSelected: (_) => setState(() => _filter = option.filter),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.line),
          Expanded(
            child: logsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text(messageOf(error))),
              data: (logs) {
                final visible = logs.where(_matches).toList();
                if (visible.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        key: Key('audit-empty'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_outlined, size: 36, color: AppColors.subtle),
                          SizedBox(height: 10),
                          Text(
                            'Belum ada catatan aktivitas.',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(kCardRadius),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < visible.length; i++) ...[
                            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
                            _AuditRow(log: visible[i]),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.log});

  final AuditLog log;

  Color get _accentColor => switch (log.action) {
    AuditAction.stockIn ||
    AuditAction.productCreated ||
    AuditAction.productUnarchived ||
    AuditAction.staffCreated ||
    AuditAction.categoryCreated ||
    AuditAction.supplierCreated ||
    AuditAction.purchaseOrderReceived ||
    AuditAction.batchAdded ||
    AuditAction.businessActivated => AppColors.primaryText,
    AuditAction.stockOut => AppColors.out,
    AuditAction.productArchived ||
    AuditAction.categoryDeleted ||
    AuditAction.purchaseOrderCancelled ||
    AuditAction.businessDeactivated => AppColors.error,
    AuditAction.productUpdated ||
    AuditAction.stockOpnameRecorded ||
    AuditAction.reportExported ||
    AuditAction.profileUpdated ||
    AuditAction.staffStatusChanged ||
    AuditAction.staffPermissionChanged ||
    AuditAction.categoryUpdated ||
    AuditAction.supplierUpdated ||
    AuditAction.supplierStatusChanged ||
    AuditAction.purchaseOrderCreated ||
    AuditAction.accountUpdated => AppColors.inkSoft,
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('audit-${log.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  log.action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _accentColor),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatFullDateTime(log.createdAt),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.muted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            log.summary,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.ink),
          ),
          const SizedBox(height: 2),
          Text(
            '${log.actorName} (${log.actorRole.label})',
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
