import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/category.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

final _categoriesStreamProvider = StreamProvider.autoDispose<List<ProductCategory>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchCategories(),
);

final _allProductsForCategoryCountProvider = StreamProvider.autoDispose<List<Product>>(
  (ref) => ref.watch(productRepositoryProvider).watchProducts(includeArchived: true),
);

/// Layar Kelola Kategori Produk (PRD Fase 2: Section 13.3 & 13.8, khusus Pemilik).
class CategoryManagementScreen extends ConsumerStatefulWidget {
  const CategoryManagementScreen({super.key});

  @override
  ConsumerState<CategoryManagementScreen> createState() => _CategoryManagementScreenState();
}

class _CategoryManagementScreenState extends ConsumerState<CategoryManagementScreen> {
  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _openCreateSheet() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _CategoryFormSheet(
        title: 'Tambah Kategori',
        submitLabel: 'Simpan Kategori',
        inputKey: const Key('category-name-input'),
        submitKey: const Key('category-save-button'),
        onSubmit: (name) => ref.read(categoryRepositoryProvider).createCategory(name),
      ),
    );
    if (created == true) {
      _showSnack('Kategori berhasil ditambahkan.');
    }
  }

  Future<void> _openRenameSheet(ProductCategory category) async {
    final renamed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _CategoryFormSheet(
        title: 'Ubah Nama Kategori',
        submitLabel: 'Simpan Perubahan',
        initialName: category.name,
        inputKey: const Key('category-rename-input'),
        submitKey: const Key('category-rename-save'),
        onSubmit: (name) => ref.read(categoryRepositoryProvider).renameCategory(category.id, name),
      ),
    );
    if (renamed == true) {
      _showSnack('Nama kategori diperbarui.');
    }
  }

  Future<void> _confirmDelete(ProductCategory category, int productCount) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('category-delete-dialog'),
        title: const Text('Hapus Kategori?'),
        content: Text(
          productCount > 0
              ? 'Kategori "${category.name}" akan dihapus dan dilepas dari $productCount produk. Data produk dan riwayat transaksi tetap aman.'
              : 'Hapus kategori "${category.name}" dari daftar kategori toko?',
          style: const TextStyle(fontSize: 13.5, color: AppColors.muted, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Batal')),
          FilledButton(
            key: const Key('category-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: AppColors.white),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(categoryRepositoryProvider).deleteCategory(category.id);
      _showSnack('Kategori "${category.name}" dihapus.');
    } on Object catch (e) {
      _showSnack(messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    if (session != null && !session.canManageProducts) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
          title: const Text('Kelola Kategori'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              key: Key('categories-restricted'),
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
                  'Pengelolaan kategori produk hanya dapat dilakukan oleh akun Pemilik (Owner).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final categoriesAsync = ref.watch(_categoriesStreamProvider);
    final products = ref.watch(_allProductsForCategoryCountProvider).value ?? const <Product>[];

    int countProductsFor(ProductCategory cat) {
      final lower = cat.name.trim().toLowerCase();
      return products.where((p) => p.categoryId == cat.id || (p.category?.trim().toLowerCase() == lower)).length;
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.profile)),
        title: const Text('Kelola Kategori Produk'),
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(padding: const EdgeInsets.all(24), child: Text(messageOf(error))),
        ),
        data: (categories) {
          if (categories.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
              children: [
                Container(
                  key: const Key('categories-empty'),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(kCardRadius),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.category_outlined, size: 34, color: AppColors.subtle),
                      SizedBox(height: 8),
                      Text(
                        'Belum ada kategori tersimpan',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Tambahkan kategori produk agar katalog lebih rapi dan mudah difilter.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  'DAFTAR KATEGORI TOKO',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppColors.muted,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(kCardRadius),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < categories.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.line),
                      _CategoryRow(
                        category: categories[i],
                        productCount: countProductsFor(categories[i]),
                        onRename: () => _openRenameSheet(categories[i]),
                        onDelete: () => _confirmDelete(categories[i], countProductsFor(categories[i])),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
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
            key: const Key('category-add-button'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _openCreateSheet,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Tambah Kategori'),
          ),
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.productCount,
    required this.onRename,
    required this.onDelete,
  });

  final ProductCategory category;
  final int productCount;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('category-${category.id}'),
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  '$productCount produk',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('category-rename-${category.id}'),
            tooltip: 'Ubah nama kategori',
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            onPressed: onRename,
            icon: const Icon(Icons.edit_outlined, size: 19, color: AppColors.muted),
          ),
          IconButton(
            key: Key('category-delete-${category.id}'),
            tooltip: 'Hapus kategori',
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.error),
          ),
        ],
      ),
    );
  }
}

class _CategoryFormSheet extends StatefulWidget {
  const _CategoryFormSheet({
    required this.title,
    required this.submitLabel,
    required this.inputKey,
    required this.submitKey,
    required this.onSubmit,
    this.initialName = '',
  });

  final String title;
  final String submitLabel;
  final String initialName;
  final Key inputKey;
  final Key submitKey;
  final Future<ProductCategory> Function(String name) onSubmit;

  @override
  State<_CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends State<_CategoryFormSheet> {
  late final TextEditingController _name;
  bool _saving = false;
  String? _fieldError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _fieldError = null;
      _formError = null;
    });
    try {
      await widget.onSubmit(_name.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldError = e.fieldErrors['name'];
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
                      widget.title,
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
              const SizedBox(height: 4),
              TextField(
                key: widget.inputKey,
                controller: _name,
                maxLength: kMaxCategoryLength,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_fieldError != null || _formError != null) {
                    setState(() {
                      _fieldError = null;
                      _formError = null;
                    });
                  }
                },
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  labelText: 'Nama Kategori',
                  hintText: 'Contoh: Minuman Dingin',
                  counterText: '',
                  errorText: _fieldError,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: widget.submitKey,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : Text(widget.submitLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
