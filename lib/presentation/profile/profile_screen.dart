import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/storage/store_logo_storage.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/logout_flow.dart';
import 'package:stokflow/presentation/lock/app_lock_tile.dart';
import 'package:stokflow/presentation/profile/edit_profile_sheet.dart';
import 'package:stokflow/presentation/profile/profile_sections.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';

/// Layar Profil Bisnis & Pengaturan Akun (PRD Sec 10.2 & 15, FR-02, FR-03, FR-19, FR-20).
/// Menampilkan identitas toko & pemilik, status sinkronisasi offline-first, menu operasional,
/// cek pembaruan, diagnostik, dan tombol keluar akun.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _checkingUpdate = false;
  bool _updatingLogo = false;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openLogoPickerSheet(AuthSession session) async {
    if (!session.canEditProfile || _updatingLogo) return;
    final hasLogo = session.logoPath != null && session.logoPath!.trim().isNotEmpty;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            key: const Key('profile-logo-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Foto Profil / Logo Toko',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              ListTile(
                key: const Key('logo-pick-gallery'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.photo_library_outlined, size: 20, color: AppColors.ink),
                title: const Text(
                  'Pilih dari Galeri',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.ink),
                ),
                onTap: () => Navigator.of(sheetContext).pop('gallery'),
              ),
              ListTile(
                key: const Key('logo-pick-camera'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.camera_alt_outlined, size: 20, color: AppColors.ink),
                title: const Text(
                  'Ambil dari Kamera',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.ink),
                ),
                onTap: () => Navigator.of(sheetContext).pop('camera'),
              ),
              if (hasLogo)
                ListTile(
                  key: const Key('logo-remove'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: const Icon(Icons.delete_outline, size: 20, color: AppColors.error),
                  title: const Text(
                    'Hapus Foto Profil',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.error),
                  ),
                  onTap: () => Navigator.of(sheetContext).pop('remove'),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    setState(() => _updatingLogo = true);
    try {
      final logoService = ref.read(storeLogoServiceProvider);
      final authRepo = ref.read(authRepositoryProvider);
      if (choice == 'remove') {
        await logoService.deleteLogo(businessId: session.businessId, currentPath: session.logoPath);
        await authRepo.updateProfile(
          UpdateProfileInput(
            userName: session.userName,
            businessName: session.businessName,
            businessType: session.businessType,
            address: session.address,
            logoPath: null,
            updateLogo: true,
          ),
        );
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.profileUpdated,
              entityType: 'BUSINESS',
              entityId: session.businessId,
              summary: 'Hapus logo toko ${session.businessName}',
            );
        _showSnack('Logo toko dihapus.');
      } else {
        final source = choice == 'camera' ? StoreLogoSource.camera : StoreLogoSource.gallery;
        final savedPath = await logoService.pickAndSaveLogo(businessId: session.businessId, source: source);
        if (savedPath == null || !mounted) return;
        await authRepo.updateProfile(
          UpdateProfileInput(
            userName: session.userName,
            businessName: session.businessName,
            businessType: session.businessType,
            address: session.address,
            logoPath: savedPath,
            updateLogo: true,
          ),
        );
        await ref
            .read(auditLogRepositoryProvider)
            .record(
              action: AuditAction.profileUpdated,
              entityType: 'BUSINESS',
              entityId: session.businessId,
              summary: 'Ubah logo toko ${session.businessName}',
            );
        _showSnack('Logo toko diperbarui.');
      }
    } on Object catch (e) {
      _showSnack(messageOf(e));
    } finally {
      if (mounted) setState(() => _updatingLogo = false);
    }
  }

  Future<void> _openEditProfileSheet(AuthSession session) async {
    if (!session.canEditProfile) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => EditProfileSheet(
        session: session,
        onSave: (input) async {
          final updated = await ref.read(authRepositoryProvider).updateProfile(input);
          await ref
              .read(auditLogRepositoryProvider)
              .record(
                action: AuditAction.profileUpdated,
                entityType: 'BUSINESS',
                entityId: updated.businessId,
                summary: 'Ubah profil toko ${updated.businessName}',
              );
        },
      ),
    );
    if (saved == true && mounted) {
      _showSnack('Profil toko diperbarui.');
    }
  }

  Future<void> _runSyncAction(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final checker = ref.read(appUpdateCheckerProvider);
      final result = await checker.checkForUpdate();
      if (!mounted) return;
      setState(() => _checkingUpdate = false);
      if (!result.hasUpdate || result.latest == null) {
        _showSnack('Aplikasi sudah menggunakan versi terbaru.');
        return;
      }

      final info = result.latest!;
      final preferredUrl = info.preferredDownloadUrl(
        isIos: defaultTargetPlatform == TargetPlatform.iOS,
        isAndroidArm32: checker.isAndroidArm32,
      );
      final notesPreview = info.notesMarkdown.length > 260
          ? '${info.notesMarkdown.substring(0, 259).trimRight()}…'
          : info.notesMarkdown;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('update-available-dialog'),
          title: Text('Pembaruan ${info.tag} Tersedia'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Versi ${info.version} (Build ${info.buildNumber}) sudah tersedia.',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                if (notesPreview.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(notesPreview, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
                ],
                if (preferredUrl.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(preferredUrl, style: const TextStyle(fontSize: 11.5, color: AppColors.primaryText)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Tutup')),
            if (preferredUrl.isNotEmpty)
              FilledButton(
                key: const Key('update-copy-link'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: preferredUrl));
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  _showSnack('Tautan unduhan pembaruan disalin.');
                },
                child: const Text('Salin Tautan'),
              ),
          ],
        ),
      );
    } on Object catch (e) {
      _showSnack(messageOf(e));
    } finally {
      if (mounted && _checkingUpdate) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _openDiagnosticsDialog() async {
    final reporter = ref.read(errorReporterProvider);
    final updateChecker = ref.read(appUpdateCheckerProvider);
    final summaryText = reporter.formatDiagnosticSummary(
      appVersion: updateChecker.currentVersion,
      buildNumber: updateChecker.currentBuildNumber,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('diagnostics-dialog'),
        title: const Text('Diagnostik Aplikasi'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Catatan error ter-sanitasi (bebas token JWT, password, email, maupun nomor HP) untuk keperluan UAT.',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 10),
              SelectableText(
                summaryText,
                key: const Key('diagnostics-summary-text'),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.ink,
                  height: 1.35,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (reporter.count > 0)
            TextButton(
              key: const Key('diagnostics-clear'),
              onPressed: () {
                reporter.clear();
                Navigator.of(dialogContext).pop();
                if (mounted) setState(() {});
              },
              child: const Text('Bersihkan'),
            ),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Tutup')),
          FilledButton(
            key: const Key('diagnostics-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: summaryText));
              if (!dialogContext.mounted) return;
              Navigator.of(dialogContext).pop();
              _showSnack('Ringkasan diagnostik disalin.');
            },
            child: const Text('Salin'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(sessionProvider);
    final summary = ref.watch(syncSummaryProvider).value;
    final updateChecker = ref.watch(appUpdateCheckerProvider);
    final errorReporter = ref.watch(errorReporterProvider);
    final flags = ref.watch(featureFlagsProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        title: const Text('Profil Bisnis'),
      ),
      body: sessionAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(messageOf(error), textAlign: TextAlign.center),
          ),
        ),
        data: (session) {
          if (session == null) {
            return Center(
              child: Text(
                'Sesi tidak tersedia.',
                key: const Key('profile-no-session'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }

          final showStaff = session.canManageStaff && flags.enableStaffManagement;
          final showAdmin = session.isSuperAdmin && flags.enableSuperAdminConsole;
          final showOperations =
              session.canExportReports ||
              session.canViewAuditLogs ||
              showStaff ||
              session.canManageProducts ||
              session.canManageSuppliers ||
              session.canManageBatches ||
              session.canRunStockOpname ||
              showAdmin;

          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.52, 0.52, 1.0],
                      colors: [AppColors.primary, AppColors.primary, AppColors.canvas, AppColors.canvas],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: StoreIdentityCard(
                      session: session,
                      isInactive: summary?.issue == SyncIssue.businessInactive,
                      onChangeLogo: session.canEditProfile ? () => _openLogoPickerSheet(session) : null,
                      onEditProfile: session.canEditProfile ? () => _openEditProfileSheet(session) : null,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const ProfileSectionHeading('SINKRONISASI'),
                      const SizedBox(height: 8),
                      SyncStatusSection(
                        summary: summary,
                        onSyncNow: () => _runSyncAction(() => ref.read(syncRepositoryProvider).syncNow()),
                        onRetryFailed: () => _runSyncAction(() => ref.read(syncRepositoryProvider).retryFailed()),
                      ),
                      if (showOperations) ...[
                        const SizedBox(height: 24),
                        const ProfileSectionHeading('OPERASIONAL & LAPORAN'),
                        const SizedBox(height: 8),
                        OperationsSection(
                          onOpenReports: session.canExportReports ? () => context.push(AppRoutes.reports) : null,
                          onOpenOpname: session.canRunStockOpname ? () => context.push(AppRoutes.stockOpname) : null,
                          onOpenBatches: session.canManageBatches ? () => context.push(AppRoutes.batches) : null,
                          onOpenSuppliers: session.canManageSuppliers ? () => context.push(AppRoutes.suppliers) : null,
                          onOpenPo: session.canManageSuppliers ? () => context.push(AppRoutes.purchaseOrders) : null,
                          onOpenCategories: session.canManageProducts ? () => context.push(AppRoutes.categories) : null,
                          onOpenStaff: showStaff ? () => context.push(AppRoutes.staff) : null,
                          onOpenAuditLogs: session.canViewAuditLogs ? () => context.push(AppRoutes.auditLogs) : null,
                          onOpenAdmin: showAdmin ? () => context.push(AppRoutes.admin) : null,
                        ),
                      ],
                      const SizedBox(height: 24),
                      const ProfileSectionHeading('APLIKASI'),
                      const SizedBox(height: 8),
                      AppUpdateSection(
                        versionLabel: 'v${updateChecker.currentVersion} (${updateChecker.currentBuildNumber})',
                        checking: _checkingUpdate,
                        diagnosticsCount: errorReporter.count,
                        onCheckUpdate: _checkForUpdate,
                        onOpenDiagnostics: _openDiagnosticsDialog,
                      ),
                      const SizedBox(height: 24),
                      const ProfileSectionHeading('KEAMANAN'),
                      const SizedBox(height: 8),
                      AppLockTile(onMessage: _showSnack),
                      const SizedBox(height: 24),
                      const ProfileSectionHeading('SESI AKUN'),
                      const SizedBox(height: 8),
                      AccountSessionRow(onLogout: () => confirmAndLogout(context, ref)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
