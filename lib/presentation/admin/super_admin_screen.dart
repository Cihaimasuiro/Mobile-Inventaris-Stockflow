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
import 'package:stokflow/domain/entities/super_admin_models.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

enum _AdminTab { businesses, accounts, logs }

final _platformStatsProvider = StreamProvider.autoDispose<PlatformStats>(
  (ref) => ref.watch(superAdminRepositoryProvider).watchDashboardStats(),
);

final _platformBusinessesProvider = StreamProvider.autoDispose<List<PlatformBusiness>>(
  (ref) => ref.watch(superAdminRepositoryProvider).watchBusinesses(),
);

final _platformAccountsProvider = StreamProvider.autoDispose<List<PlatformAccount>>(
  (ref) => ref.watch(superAdminRepositoryProvider).watchAccounts(),
);

final _platformLogsProvider = StreamProvider.autoDispose<List<AuditLog>>(
  (ref) => ref.watch(superAdminRepositoryProvider).watchPlatformAuditLogs(limit: 200),
);

/// Layar Konsol Super Admin Platform (PRD Fase 3: FR-27..FR-34, khusus `SUPER_ADMIN`).
class SuperAdminScreen extends ConsumerStatefulWidget {
  const SuperAdminScreen({super.key});

  @override
  ConsumerState<SuperAdminScreen> createState() => _SuperAdminScreenState();
}

class _SuperAdminScreenState extends ConsumerState<SuperAdminScreen> {
  _AdminTab _tab = _AdminTab.businesses;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _toggleBusiness(PlatformBusiness biz) async {
    final deactivating = biz.isActive;
    String? reason;
    if (deactivating) {
      final result = await showDialog<String>(
        context: context,
        builder: (_) => _DeactivateBusinessDialog(businessName: biz.name),
      );
      if (result == null || !mounted) return;
      reason = result;
    }

    try {
      await ref
          .read(superAdminRepositoryProvider)
          .setBusinessStatus(biz.id, deactivating ? BusinessStatus.inactive : BusinessStatus.active, reason: reason);
      _showSnack(deactivating ? 'Bisnis "${biz.name}" dinonaktifkan.' : 'Bisnis "${biz.name}" diaktifkan kembali.');
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  Future<void> _editAccount(PlatformAccount account) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _EditAccountSheet(
        account: account,
        onSubmit: ({required name, email, phone, required status}) => ref
            .read(superAdminRepositoryProvider)
            .updateAccount(account.id, name: name, email: email, phone: phone, status: status),
      ),
    );
    if (saved == true) {
      _showSnack('Data akun diperbarui.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session == null || !session.isSuperAdmin) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Konsol Super Admin'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('admin-restricted'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.admin_panel_settings_outlined, size: 36, color: AppColors.muted),
                SizedBox(height: 10),
                Text(
                  'Akses Khusus Super Admin',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                SizedBox(height: 6),
                Text(
                  'Dashboard platform hanya dapat diakses oleh akun ber-peran SUPER_ADMIN.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final stats = ref.watch(_platformStatsProvider).value;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Konsol Super Admin'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: AppColors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stats != null)
                  Container(
                    key: const Key('admin-stats-card'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(kRadius),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _StatColumn(
                            label: 'Bisnis',
                            primary: '${stats.totalBusinesses}',
                            detail: '${stats.activeBusinesses} aktif · ${stats.inactiveBusinesses} nonaktif',
                          ),
                        ),
                        Container(width: 1, height: 34, color: AppColors.line),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _StatColumn(
                            label: 'Akun',
                            primary: '${stats.totalAccounts}',
                            detail: '${stats.activeAccounts} aktif · ${stats.inactiveAccounts} nonaktif',
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final item in [
                      (t: _AdminTab.businesses, key: const Key('admin-tab-businesses'), label: 'Bisnis'),
                      (t: _AdminTab.accounts, key: const Key('admin-tab-accounts'), label: 'Akun'),
                      (t: _AdminTab.logs, key: const Key('admin-tab-logs'), label: 'Log Aktivitas'),
                    ])
                      ChoiceChip(
                        key: item.key,
                        label: Text(item.label),
                        selected: _tab == item.t,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        selectedColor: AppColors.primaryDark,
                        backgroundColor: AppColors.white,
                        side: BorderSide(color: _tab == item.t ? AppColors.primaryDark : AppColors.lineStrong),
                        shape: const StadiumBorder(),
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: _tab == item.t ? FontWeight.w700 : FontWeight.w600,
                          color: _tab == item.t ? AppColors.white : AppColors.inkSoft,
                        ),
                        onSelected: (_) => setState(() => _tab = item.t),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.line),
          Expanded(
            child: switch (_tab) {
              _AdminTab.businesses => _BusinessesTab(onToggle: _toggleBusiness),
              _AdminTab.accounts => _AccountsTab(onEdit: _editAccount),
              _AdminTab.logs => const _PlatformLogsTab(),
            },
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.primary, required this.detail});

  final String label;
  final String primary;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label: $primary',
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(detail, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
      ],
    );
  }
}

class _BusinessesTab extends ConsumerWidget {
  const _BusinessesTab({required this.onToggle});

  final ValueChanged<PlatformBusiness> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bizAsync = ref.watch(_platformBusinessesProvider);
    return bizAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(messageOf(e))),
      data: (items) {
        if (items.isEmpty) {
          return const Center(
            child: Text('Belum ada bisnis terdaftar.', style: TextStyle(color: AppColors.muted)),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final b = items[i];
            return Container(
              key: ValueKey('admin-biz-${b.id}'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${b.name} (${b.code})',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${b.isActive ? 'Aktif' : 'Nonaktif'} · ${b.accountCount} akun',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: b.isActive ? AppColors.primaryText : AppColors.error,
                          ),
                        ),
                        if (!b.isActive && b.deactivationReason != null && b.deactivationReason!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Alasan: ${b.deactivationReason}',
                            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: Key('admin-toggle-biz-${b.id}'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: b.isActive ? AppColors.error : AppColors.primaryText,
                      side: BorderSide(color: b.isActive ? AppColors.error : AppColors.primary),
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 38),
                    ),
                    onPressed: () => onToggle(b),
                    child: Text(b.isActive ? 'Nonaktifkan' : 'Aktifkan', style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _AccountsTab extends ConsumerWidget {
  const _AccountsTab({required this.onEdit});

  final ValueChanged<PlatformAccount> onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accAsync = ref.watch(_platformAccountsProvider);
    return accAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(messageOf(e))),
      data: (items) {
        if (items.isEmpty) {
          return const Center(
            child: Text('Belum ada akun pengguna.', style: TextStyle(color: AppColors.muted)),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final a = items[i];
            final contact = a.email ?? a.phone ?? '-';
            final reasonSuffix = (!a.isActive && a.inactiveReason != null) ? ' (${a.inactiveReason!.label})' : '';
            return Container(
              key: ValueKey('admin-acc-${a.id}'),
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${a.name} (${a.role.label})',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${a.businessCode ?? 'PLATFORM'} · $contact',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${a.status.label}$reasonSuffix',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: a.isActive ? AppColors.primaryText : AppColors.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('admin-edit-acc-${a.id}'),
                    tooltip: 'Edit akun',
                    constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
                    onPressed: () => onEdit(a),
                    icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.muted),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _PlatformLogsTab extends ConsumerWidget {
  const _PlatformLogsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(_platformLogsProvider);
    return logsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(messageOf(e))),
      data: (logs) {
        if (logs.isEmpty) {
          return const Center(
            child: Text('Belum ada log aktivitas.', style: TextStyle(color: AppColors.muted)),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: logs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (_, i) {
            final log = logs[i];
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          log.action.label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryText,
                          ),
                        ),
                      ),
                      Text(
                        formatFullDateTime(log.createdAt),
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(log.summary, style: const TextStyle(fontSize: 13, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(
                    '${log.actorName} (${log.actorRole.label})',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _EditAccountSheet extends StatefulWidget {
  const _EditAccountSheet({required this.account, required this.onSubmit});

  final PlatformAccount account;
  final Future<PlatformAccount> Function({
    required String name,
    String? email,
    String? phone,
    required StaffStatus status,
  })
  onSubmit;

  @override
  State<_EditAccountSheet> createState() => _EditAccountSheetState();
}

class _EditAccountSheetState extends State<_EditAccountSheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late bool _active;
  bool _saving = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.account.name);
    _email = TextEditingController(text: widget.account.email ?? '');
    _phone = TextEditingController(text: widget.account.phone ?? '');
    _active = widget.account.isActive;
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.onSubmit(
        name: _name.text,
        email: _email.text,
        phone: _phone.text,
        status: _active ? StaffStatus.active : StaffStatus.inactive,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = messageOf(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, insetBottom + 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit Akun Pengguna',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, size: 20, color: AppColors.muted),
                  ),
                ],
              ),
              if (_formError != null) ...[FormErrorBanner(message: _formError!), const SizedBox(height: 10)],
              TextField(
                key: const Key('admin-acc-name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama Lengkap'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('admin-acc-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('admin-acc-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Nomor HP'),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const Key('admin-acc-active-toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeTrackColor: AppColors.primary,
                value: _active,
                onChanged: _saving ? null : (v) => setState(() => _active = v),
                title: const Text(
                  'Status Akun Aktif',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                subtitle: const Text(
                  'Penonaktifan manual tetap nonaktif meski bisnis diaktifkan kembali.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('admin-acc-save'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Perubahan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeactivateBusinessDialog extends StatefulWidget {
  const _DeactivateBusinessDialog({required this.businessName});

  final String businessName;

  @override
  State<_DeactivateBusinessDialog> createState() => _DeactivateBusinessDialogState();
}

class _DeactivateBusinessDialogState extends State<_DeactivateBusinessDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('admin-deactivate-dialog'),
      title: Text('Nonaktifkan ${widget.businessName}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Seluruh akun aktif milik bisnis ini akan otomatis berstatus Nonaktif (BUSINESS_INACTIVE). Data produk dan transaksi tetap aman.',
            style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin-deactivate-reason'),
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Alasan penonaktifan (opsional)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
        FilledButton(
          key: const Key('admin-deactivate-confirm'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: AppColors.white),
          onPressed: () => Navigator.of(context).pop(_reason.text.trim()),
          child: const Text('Nonaktifkan'),
        ),
      ],
    );
  }
}
