import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/sync_summary.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/shared/store_avatar.dart';
import 'package:stokflow/presentation/shared/sync_status_line.dart';

/// Judul seksi ringkas berhuruf kapital pada Layar Profil Bisnis.
class ProfileSectionHeading extends StatelessWidget {
  const ProfileSectionHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: AppColors.muted),
      ),
    );
  }
}

String? _businessTypeLabel(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  for (final item in kBusinessTypes) {
    if (item.$1 == trimmed) return item.$2;
  }
  return trimmed;
}

/// Kartu identitas toko & pemilik beserta avatar logo dan status aktif.
class StoreIdentityCard extends StatelessWidget {
  const StoreIdentityCard({
    required this.session,
    required this.isInactive,
    this.onChangeLogo,
    this.onEditProfile,
    super.key,
  });

  final AuthSession session;
  final bool isInactive;
  final VoidCallback? onChangeLogo;
  final VoidCallback? onEditProfile;

  @override
  Widget build(BuildContext context) {
    final dotColor = isInactive ? AppColors.error : AppColors.primary;
    final statusColor = isInactive ? AppColors.error : AppColors.primaryText;
    final typeLabel = _businessTypeLabel(session.businessType);
    final address = session.address?.trim();
    final extraParts = [?typeLabel, if (address != null && address.isNotEmpty) address];

    return Container(
      key: const Key('profile-store-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          StoreAvatar(
            name: session.businessName,
            logoPath: session.logoPath,
            size: 54,
            borderRadius: 14,
            onTap: onChangeLogo,
            buttonKey: const Key('profile-change-logo'),
            showEditIndicator: onChangeLogo != null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.businessName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Kode ${session.businessCode} · ${session.userName} (${session.role.label})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                if (extraParts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    extraParts.join(' · '),
                    key: const Key('profile-business-meta'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  key: const Key('profile-business-status'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isInactive ? 'Nonaktif' : 'Aktif',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: statusColor),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onEditProfile != null)
            IconButton(
              key: const Key('profile-edit-button'),
              tooltip: 'Ubah profil toko',
              onPressed: onEditProfile,
              constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.muted),
            ),
        ],
      ),
    );
  }
}

/// Seksi status sinkronisasi offline-first & tombol Sinkronkan / Coba Lagi.
class SyncStatusSection extends StatelessWidget {
  const SyncStatusSection({required this.summary, required this.onSyncNow, required this.onRetryFailed, super.key});

  final SyncSummary? summary;
  final VoidCallback onSyncNow;
  final VoidCallback onRetryFailed;

  ({String label, Color dot, Color text}) _resolveStatus(SyncSummary? s) {
    if (s == null) {
      return (label: 'Memuat', dot: AppColors.subtle, text: AppColors.muted);
    }
    if (s.issue == SyncIssue.authRequired) {
      return (label: 'Sesi berakhir', dot: AppColors.error, text: AppColors.error);
    }
    if (s.issue == SyncIssue.businessInactive) {
      return (label: 'Toko nonaktif', dot: AppColors.error, text: AppColors.error);
    }
    if (s.isSyncing) {
      return (label: 'Menyinkronkan', dot: AppColors.primary, text: AppColors.primaryText);
    }
    if (s.isOffline) {
      return (label: 'Offline', dot: AppColors.pending, text: AppColors.pendingText);
    }
    if (s.failedCount > 0) {
      return (label: 'Gagal sinkron', dot: AppColors.error, text: AppColors.error);
    }
    if (s.serverRejecting && s.pendingCount > 0) {
      return (label: 'Menunggu server', dot: AppColors.pending, text: AppColors.pendingText);
    }
    if (s.pendingCount > 0) {
      return (label: 'Menunggu sinkron', dot: AppColors.pending, text: AppColors.ink);
    }
    return (label: 'Tersinkron', dot: AppColors.primary, text: AppColors.primaryText);
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final status = _resolveStatus(s);
    final isSyncing = s?.isSyncing ?? false;
    final pendingCount = s?.pendingCount ?? 0;
    final failedCount = s?.failedCount ?? 0;
    final lastSyncedText = s?.lastSyncedAt != null ? formatFullDateTime(s!.lastSyncedAt!) : 'Belum pernah';
    final issueMessage = s?.issue != null ? syncStatusMessage(s!) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('profile-sync-card'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(kCardRadius),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      const Text('Status', style: TextStyle(fontSize: 13.5, color: AppColors.muted)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            key: const Key('profile-sync-state'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(color: status.dot, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  status.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: status.text),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: AppColors.line),
              ProfileInfoRow(
                label: 'Sinkron terakhir',
                value: lastSyncedText,
                valueKey: const Key('profile-last-synced'),
              ),
              const Divider(height: 1, color: AppColors.line),
              ProfileInfoRow(
                label: 'Antrean lokal',
                value: '$pendingCount data',
                valueKey: const Key('profile-pending-count'),
                valueWeight: pendingCount > 0 ? FontWeight.w700 : FontWeight.w500,
                valueColor: pendingCount > 0 ? AppColors.ink : AppColors.muted,
              ),
              const Divider(height: 1, color: AppColors.line),
              ProfileInfoRow(
                label: 'Gagal sinkron',
                value: '$failedCount data',
                valueKey: const Key('profile-failed-count'),
                valueWeight: failedCount > 0 ? FontWeight.w700 : FontWeight.w500,
                valueColor: failedCount > 0 ? AppColors.error : AppColors.muted,
              ),
            ],
          ),
        ),
        if (issueMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.errorTint,
              borderRadius: BorderRadius.circular(kRadius),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.24)),
            ),
            child: Text(
              issueMessage,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.error, height: 1.35),
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('profile-sync-now'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            disabledBackgroundColor: AppColors.primaryDark.withValues(alpha: 0.6),
            disabledForegroundColor: AppColors.white,
          ),
          onPressed: isSyncing ? null : onSyncNow,
          child: isSyncing
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                    ),
                    SizedBox(width: 8),
                    Flexible(child: Text('Menyinkronkan...', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                )
              : const Text('Sinkronkan Sekarang'),
        ),
        if (failedCount > 0) ...[
          const SizedBox(height: 10),
          FilledButton(
            key: const Key('profile-retry-failed'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kControlHeight),
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.white,
              disabledBackgroundColor: AppColors.error.withValues(alpha: 0.5),
              disabledForegroundColor: AppColors.white,
            ),
            onPressed: isSyncing ? null : onRetryFailed,
            child: const Text('Coba Lagi Data Gagal'),
          ),
        ],
      ],
    );
  }
}

/// Seksi menu Operasional & Laporan sesuai peran pengguna dan feature flags aktif.
class OperationsSection extends StatelessWidget {
  const OperationsSection({
    this.onOpenReports,
    this.onOpenOpname,
    this.onOpenBatches,
    this.onOpenSuppliers,
    this.onOpenPo,
    this.onOpenCategories,
    this.onOpenStaff,
    this.onOpenAuditLogs,
    this.onOpenAdmin,
    super.key,
  });

  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenOpname;
  final VoidCallback? onOpenBatches;
  final VoidCallback? onOpenSuppliers;
  final VoidCallback? onOpenPo;
  final VoidCallback? onOpenCategories;
  final VoidCallback? onOpenStaff;
  final VoidCallback? onOpenAuditLogs;
  final VoidCallback? onOpenAdmin;

  @override
  Widget build(BuildContext context) {
    final items = <({Key key, IconData icon, String label, String subtitle, VoidCallback onTap})>[
      if (onOpenReports != null)
        (
          key: const Key('profile-open-reports'),
          icon: Icons.assessment_outlined,
          label: 'Laporan & Nilai Aset',
          subtitle: 'Ringkasan modal aset & ekspor CSV, Excel, PDF',
          onTap: onOpenReports!,
        ),
      if (onOpenOpname != null)
        (
          key: const Key('profile-open-opname'),
          icon: Icons.fact_check_outlined,
          label: 'Stock Opname Terpandu',
          subtitle: 'Hitung stok fisik & sesuaikan selisih otomatis',
          onTap: onOpenOpname!,
        ),
      if (onOpenBatches != null)
        (
          key: const Key('profile-open-batches'),
          icon: Icons.event_available_outlined,
          label: 'Batch & Kedaluwarsa (FEFO)',
          subtitle: 'Pantau tanggal kedaluwarsa & urutan keluar FEFO',
          onTap: onOpenBatches!,
        ),
      if (onOpenSuppliers != null)
        (
          key: const Key('profile-open-suppliers'),
          icon: Icons.local_shipping_outlined,
          label: 'Supplier & Pemasok',
          subtitle: 'Kelola kontak pemasok & riwayat pasokan toko',
          onTap: onOpenSuppliers!,
        ),
      if (onOpenPo != null)
        (
          key: const Key('profile-open-po'),
          icon: Icons.receipt_long_outlined,
          label: 'Purchase Order (PO)',
          subtitle: 'Buat PO & terima barang langsung ke stok masuk',
          onTap: onOpenPo!,
        ),
      if (onOpenCategories != null)
        (
          key: const Key('profile-open-categories'),
          icon: Icons.category_outlined,
          label: 'Kelola Kategori Produk',
          subtitle: 'Tambah, ubah, atau hapus kategori katalog toko',
          onTap: onOpenCategories!,
        ),
      if (onOpenStaff != null)
        (
          key: const Key('profile-open-staff'),
          icon: Icons.group_outlined,
          label: 'Kelola Staf & Akses',
          subtitle: 'Atur akun staf dengan batasan harga modal',
          onTap: onOpenStaff!,
        ),
      if (onOpenAuditLogs != null)
        (
          key: const Key('profile-open-audit'),
          icon: Icons.history_outlined,
          label: 'Jejak Audit Aktivitas',
          subtitle: 'Riwayat perubahan produk, staf & transaksi',
          onTap: onOpenAuditLogs!,
        ),
      if (onOpenAdmin != null)
        (
          key: const Key('profile-open-admin'),
          icon: Icons.admin_panel_settings_outlined,
          label: 'Konsol Super Admin',
          subtitle: 'Dashboard platform, status bisnis, akun & log global',
          onTap: onOpenAdmin!,
        ),
    ];

    return Container(
      key: const Key('profile-operations-card'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
            _ActionRow(
              rowKey: items[i].key,
              icon: items[i].icon,
              label: items[i].label,
              subtitle: items[i].subtitle,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? const Radius.circular(kCardRadius) : Radius.zero,
                bottom: i == items.length - 1 ? const Radius.circular(kCardRadius) : Radius.zero,
              ),
              onTap: items[i].onTap,
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.rowKey,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.borderRadius,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final String label;
  final String subtitle;
  final BorderRadius borderRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: rowKey,
        borderRadius: borderRadius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Icon(icon, size: 19, color: AppColors.primaryText),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Seksi versi aplikasi, Cek Pembaruan (`version.json`), dan Diagnostik Aplikasi.
class AppUpdateSection extends StatelessWidget {
  const AppUpdateSection({
    required this.versionLabel,
    required this.checking,
    required this.diagnosticsCount,
    required this.onCheckUpdate,
    required this.onOpenDiagnostics,
    super.key,
  });

  final String versionLabel;
  final bool checking;
  final int diagnosticsCount;
  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenDiagnostics;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('profile-app-card'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ProfileInfoRow(
              label: 'Versi aplikasi',
              value: versionLabel,
              valueKey: const Key('profile-app-version'),
            ),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('profile-check-update'),
              onTap: checking ? null : onCheckUpdate,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.system_update_outlined, size: 19, color: AppColors.primaryText),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Cek Pembaruan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primaryText),
                        ),
                      ),
                      if (checking)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                        )
                      else
                        const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('profile-diagnostics'),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(kCardRadius)),
              onTap: onOpenDiagnostics,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.monitor_heart_outlined, size: 19, color: AppColors.inkSoft),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Diagnostik Aplikasi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                        ),
                      ),
                      Text(
                        '$diagnosticsCount catatan',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 19, color: AppColors.subtle),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Baris tombol keluar dari akun sesi aktif.
class AccountSessionRow extends StatelessWidget {
  const AccountSessionRow({required this.onLogout, super.key});

  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('profile-account-card'),
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        key: const Key('profile-logout'),
        borderRadius: BorderRadius.circular(kCardRadius),
        onTap: onLogout,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.logout, size: 19, color: AppColors.error),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Keluar dari Akun',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.error),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Baris pasangan label-nilai ringkas untuk kartu info Profil Bisnis.
class ProfileInfoRow extends StatelessWidget {
  const ProfileInfoRow({
    required this.label,
    required this.value,
    this.valueKey,
    this.valueColor,
    this.valueWeight = FontWeight.w500,
    super.key,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final Color? valueColor;
  final FontWeight valueWeight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: valueWeight,
                color: valueColor ?? AppColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
