import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/supplier.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

final _suppliersListProvider = StreamProvider.autoDispose.family<List<Supplier>, bool>(
  (ref, includeArchived) => ref.watch(supplierRepositoryProvider).watchSuppliers(includeArchived: includeArchived),
);

/// Layar Manajemen Supplier (PRD Fase 3, khusus Pemilik).
class SupplierManagementScreen extends ConsumerStatefulWidget {
  const SupplierManagementScreen({super.key});

  @override
  ConsumerState<SupplierManagementScreen> createState() => _SupplierManagementScreenState();
}

class _SupplierManagementScreenState extends ConsumerState<SupplierManagementScreen> {
  bool _includeArchived = false;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openFormSheet({Supplier? existing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _SupplierFormSheet(
        existing: existing,
        onSubmit: ({required name, phone, address, notes}) {
          final repo = ref.read(supplierRepositoryProvider);
          return existing == null
              ? repo.createSupplier(name: name, phone: phone, address: address, notes: notes)
              : repo.updateSupplier(existing.id, name: name, phone: phone, address: address, notes: notes);
        },
      ),
    );
    if (saved == true) {
      _showSnack(existing == null ? 'Supplier ditambahkan.' : 'Data supplier diperbarui.');
    }
  }

  Future<void> _toggleStatus(Supplier supplier) async {
    final next = supplier.isActive ? SupplierStatus.archived : SupplierStatus.active;
    try {
      await ref.read(supplierRepositoryProvider).setStatus(supplier.id, next);
      _showSnack(
        next == SupplierStatus.active
            ? 'Supplier "${supplier.name}" diaktifkan.'
            : 'Supplier "${supplier.name}" diarsipkan.',
      );
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canManageSuppliers) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Supplier'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('suppliers-restricted'),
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
                  'Data supplier hanya dapat dikelola oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final suppliersAsync = ref.watch(_suppliersListProvider(_includeArchived));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Supplier & Pemasok'),
        actions: [
          IconButton(
            key: const Key('suppliers-open-po'),
            tooltip: 'Buka Purchase Order',
            onPressed: () => context.push(AppRoutes.purchaseOrders),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'DAFTAR SUPPLIER',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppColors.muted,
                  ),
                ),
              ),
              TextButton(
                key: const Key('supplier-filter-toggle'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => setState(() => _includeArchived = !_includeArchived),
                child: Text(
                  _includeArchived ? 'Sembunyikan Arsip' : 'Tampilkan Arsip',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          suppliersAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(messageOf(e))),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Container(
                  key: const Key('suppliers-empty'),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(kCardRadius),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.local_shipping_outlined, size: 34, color: AppColors.subtle),
                      SizedBox(height: 8),
                      Text(
                        'Belum ada supplier terdaftar',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Simpan data pemasok untuk membuat Purchase Order dan mencatat restok lebih cepat.',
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
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
                      _SupplierRow(
                        supplier: items[i],
                        onEdit: () => _openFormSheet(existing: items[i]),
                        onToggleStatus: () => _toggleStatus(items[i]),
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
            key: const Key('supplier-add-button'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _openFormSheet,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Tambah Supplier'),
          ),
        ),
      ),
    );
  }
}

class _SupplierRow extends StatelessWidget {
  const _SupplierRow({required this.supplier, required this.onEdit, required this.onToggleStatus});

  final Supplier supplier;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final active = supplier.isActive;
    final meta = [
      if (supplier.phone != null && supplier.phone!.isNotEmpty) supplier.phone!,
      if (supplier.address != null && supplier.address!.isNotEmpty) supplier.address!,
      supplier.status.label,
    ].join(' · ');

    return Padding(
      key: ValueKey('supplier-${supplier.id}'),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          ProductMonogram(
            name: supplier.name,
            size: 38,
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
                  supplier.name,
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
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('supplier-edit-${supplier.id}'),
            tooltip: 'Ubah supplier',
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.muted),
          ),
          Switch.adaptive(
            key: Key('supplier-toggle-${supplier.id}'),
            value: active,
            activeTrackColor: AppColors.primary,
            onChanged: (_) => onToggleStatus(),
          ),
        ],
      ),
    );
  }
}

class _SupplierFormSheet extends StatefulWidget {
  const _SupplierFormSheet({required this.onSubmit, this.existing});

  final Supplier? existing;
  final Future<Supplier> Function({required String name, String? phone, String? address, String? notes}) onSubmit;

  @override
  State<_SupplierFormSheet> createState() => _SupplierFormSheetState();
}

class _SupplierFormSheetState extends State<_SupplierFormSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _notes;
  bool _saving = false;
  String? _nameError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _phone = TextEditingController(text: widget.existing?.phone ?? '');
    _address = TextEditingController(text: widget.existing?.address ?? '');
    _notes = TextEditingController(text: widget.existing?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _nameError = null;
      _formError = null;
    });
    try {
      await widget.onSubmit(name: _name.text, phone: _phone.text, address: _address.text, notes: _notes.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _nameError = e.fieldErrors['name'];
        _formError = e.fieldErrors['name'] == null ? e.message : null;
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
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? 'Tambah Supplier' : 'Ubah Supplier',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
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
                key: const Key('supplier-name-input'),
                controller: _name,
                maxLength: 120,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() => _nameError = null),
                decoration: InputDecoration(
                  labelText: 'Nama Supplier',
                  hintText: 'Contoh: PT Sumber Sembako',
                  counterText: '',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('supplier-phone-input'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Nomor HP / Telepon (opsional)', hintText: '081234567890'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('supplier-address-input'),
                controller: _address,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Alamat (opsional)'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('supplier-notes-input'),
                controller: _notes,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Catatan (opsional)', hintText: 'Mis. Tempo 14 hari'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('supplier-save-button'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Supplier'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
