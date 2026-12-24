import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/staff_member.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

final _staffListProvider = StreamProvider.autoDispose.family<List<StaffMember>, bool>(
  (ref, includeInactive) => ref.watch(staffRepositoryProvider).watchStaff(includeInactive: includeInactive),
);

/// Layar 11 (Fase 2): Kelola Tim & Akses Staf (`STAFF`), khusus Pemilik (`OWNER`).
/// Staf dapat memindai barcode dan mencatat transaksi, tetapi tidak dapat melihat harga modal (HPP)
/// maupun mengubah/mengarsipkan master produk.
class StaffManagementScreen extends ConsumerStatefulWidget {
  const StaffManagementScreen({super.key});

  @override
  ConsumerState<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends ConsumerState<StaffManagementScreen> {
  bool _includeInactive = true;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openAddStaffSheet() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _AddStaffSheet(
        onSubmit: (name, identifier, canViewCostPrice) => ref
            .read(staffRepositoryProvider)
            .createStaff(name: name, identifier: identifier, canViewCostPrice: canViewCostPrice),
      ),
    );
    if (added == true) {
      _showSnack('Staf berhasil ditambahkan.');
    }
  }

  Future<void> _toggleStatus(StaffMember member) async {
    final next = member.isActive ? StaffStatus.inactive : StaffStatus.active;
    try {
      await ref.read(staffRepositoryProvider).setStatus(member.id, next);
      _showSnack(
        next == StaffStatus.active ? 'Staf "${member.name}" diaktifkan.' : 'Staf "${member.name}" dinonaktifkan.',
      );
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  Future<void> _toggleCostAccess(StaffMember member) async {
    final next = !member.canViewCostPrice;
    try {
      await ref.read(staffRepositoryProvider).setCanViewCostPrice(member.id, next);
      _showSnack(
        next
            ? 'Staf "${member.name}" diizinkan melihat harga modal (HPP).'
            : 'Akses harga modal (HPP) untuk "${member.name}" disembunyikan.',
      );
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canManageStaff) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Kelola Staf'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('staff-restricted'),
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
                  'Pengelolaan akun staf hanya dapat diakses oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final staffAsync = ref.watch(_staffListProvider(_includeInactive));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Kelola Staf & Akses'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
        children: [
          Container(
            key: const Key('staff-permissions-summary'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(kCardRadius),
              border: Border.all(color: AppColors.line),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Batasan Peran Staf (RBAC)',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                SizedBox(height: 6),
                Text(
                  'Diizinkan: Scan barcode, lihat katalog & stok, catat Barang Masuk/Keluar.\n'
                  'Dibatasi: Ubah/arsip produk, laporan aset, & jejak audit. Harga modal (HPP) disembunyikan default dan dapat diatur per staf.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'DAFTAR STAF TOKO',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppColors.muted,
                  ),
                ),
              ),
              TextButton(
                key: const Key('staff-filter-toggle'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => setState(() => _includeInactive = !_includeInactive),
                child: Text(
                  _includeInactive ? 'Sembunyikan Nonaktif' : 'Tampilkan Semua',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          staffAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(messageOf(error))),
            ),
            data: (members) {
              if (members.isEmpty) {
                return Container(
                  key: const Key('staff-empty'),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(kCardRadius),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.group_outlined, size: 34, color: AppColors.subtle),
                      SizedBox(height: 8),
                      Text(
                        'Belum ada akun staf terdaftar',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Tambahkan kasir atau admin gudang agar operasional tercatat per pelaku.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                );
              }

              return Container(
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(kCardRadius),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < members.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
                      _StaffRow(
                        member: members[i],
                        onToggle: () => _toggleStatus(members[i]),
                        onToggleCostAccess: () => _toggleCostAccess(members[i]),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: const BoxDecoration(
            color: AppColors.white,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: FilledButton.icon(
            key: const Key('staff-add-button'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _openAddStaffSheet,
            icon: const Icon(Icons.person_add_outlined, size: 18),
            label: const Text('Tambah Staf'),
          ),
        ),
      ),
    );
  }
}

class _StaffRow extends StatelessWidget {
  const _StaffRow({required this.member, required this.onToggle, required this.onToggleCostAccess});

  final StaffMember member;
  final VoidCallback onToggle;
  final VoidCallback onToggleCostAccess;

  @override
  Widget build(BuildContext context) {
    final active = member.isActive;
    return Padding(
      key: ValueKey('staff-${member.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProductMonogram(
                name: member.name,
                size: 40,
                borderRadius: 10,
                twoLetter: true,
                backgroundColor: active ? AppColors.primaryTint : AppColors.surfaceAlt,
                foregroundColor: active ? AppColors.primaryText : AppColors.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: active ? AppColors.ink : AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${member.identifier} · ${member.status.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch.adaptive(
                key: Key('staff-toggle-${member.id}'),
                value: active,
                activeTrackColor: AppColors.primary,
                onChanged: (_) => onToggle(),
              ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            key: Key('staff-cost-toggle-${member.id}'),
            borderRadius: BorderRadius.circular(8),
            onTap: onToggleCostAccess,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinTouchTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      member.canViewCostPrice ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      size: 16,
                      color: member.canViewCostPrice ? AppColors.primaryText : AppColors.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        member.canViewCostPrice
                            ? 'Akses harga modal (HPP): Boleh lihat'
                            : 'Akses harga modal (HPP): Tersembunyi',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: member.canViewCostPrice ? AppColors.primaryText : AppColors.muted,
                        ),
                      ),
                    ),
                    Text(
                      member.canViewCostPrice ? 'Sembunyikan' : 'Izinkan',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddStaffSheet extends StatefulWidget {
  const _AddStaffSheet({required this.onSubmit});

  final Future<StaffMember> Function(String name, String identifier, bool canViewCostPrice) onSubmit;

  @override
  State<_AddStaffSheet> createState() => _AddStaffSheetState();
}

class _AddStaffSheetState extends State<_AddStaffSheet> {
  final _name = TextEditingController();
  final _identifier = TextEditingController();
  bool _canViewCostPrice = false;
  bool _saving = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;

  @override
  void dispose() {
    _name.dispose();
    _identifier.dispose();
    super.dispose();
  }

  void _clearError(String field) {
    if (!_fieldErrors.containsKey(field) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(field);
      _formError = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _fieldErrors = const {};
      _formError = null;
    });
    try {
      await widget.onSubmit(_name.text, _identifier.text, _canViewCostPrice);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
        _saving = false;
      });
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
            key: const Key('staff-add-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Tambah Akun Staf',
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
              const SizedBox(height: 4),
              TextField(
                key: const Key('staff-name-input'),
                controller: _name,
                maxLength: 100,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearError('name'),
                decoration: InputDecoration(
                  labelText: 'Nama Lengkap Staf',
                  hintText: 'Contoh: Rina Kasir',
                  counterText: '',
                  errorText: _fieldErrors['name'],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('staff-identifier-input'),
                controller: _identifier,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _clearError('identifier'),
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  labelText: 'Email atau Nomor HP',
                  hintText: 'Contoh: 081234567890',
                  errorText: _fieldErrors['identifier'],
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const Key('staff-add-cost-toggle'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                activeTrackColor: AppColors.primary,
                value: _canViewCostPrice,
                onChanged: _saving ? null : (v) => setState(() => _canViewCostPrice = v),
                title: const Text(
                  'Izinkan lihat harga modal (HPP)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                subtitle: const Text(
                  'Default nonaktif agar harga beli tetap rahasia.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('staff-save-button'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Staf'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
