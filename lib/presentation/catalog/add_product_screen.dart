import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/domain/validation/product_input_validator.dart';
import 'package:stokflow/presentation/catalog/product_form_fields.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

/// Layar 03: Form Tambah Produk (FR-04 sampai FR-07).
/// Menyimpan master produk ke database lokal dengan status sinkronisasi PENDING.
class AddProductScreen extends ConsumerStatefulWidget {
  const AddProductScreen({this.initialBarcode, super.key});

  final String? initialBarcode;

  @override
  ConsumerState<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends ConsumerState<AddProductScreen> {
  late final TextEditingController _barcode;
  final _name = TextEditingController();
  final _initialStock = TextEditingController();
  final _costPrice = TextEditingController();
  final _sellingPrice = TextEditingController();

  String _unit = kProductUnits.first;
  bool _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;

  @override
  void initState() {
    super.initState();
    _barcode = TextEditingController(text: widget.initialBarcode?.trim() ?? '');
  }

  @override
  void dispose() {
    for (final c in [_barcode, _name, _initialStock, _costPrice, _sellingPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clearFieldError(String field) {
    if (!_fieldErrors.containsKey(field) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(field);
      _formError = null;
    });
  }

  Future<void> _scanBarcode() async {
    final scanned = await context.push<String>('${AppRoutes.scan}?mode=pick');
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    setState(() {
      _barcode.text = scanned.trim();
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('skuBarcode');
      _formError = null;
    });
  }

  Future<void> _submit() async {
    final stockText = _initialStock.text.trim();
    final parsedStock = stockText.isEmpty ? 0 : parseStockInput(stockText);
    final costText = _costPrice.text.trim();
    final parsedCost = costText.isEmpty ? 0 : parseRupiahInput(costText);
    final sellText = _sellingPrice.text.trim();
    final parsedSell = parseRupiahInput(sellText);

    final input = ProductInput(
      name: _name.text,
      unit: _unit,
      sellingPrice: parsedSell ?? 0,
      costPrice: parsedCost ?? 0,
      skuBarcode: _barcode.text,
    );

    final errors = validateProductInput(input, initialStock: parsedStock ?? 0);
    if (stockText.isNotEmpty && parsedStock == null) {
      errors['initialStock'] = 'Stok awal harus berupa angka.';
    }
    if (costText.isNotEmpty && parsedCost == null) {
      errors['costPrice'] = 'Harga modal harus berupa angka.';
    }
    if (sellText.isEmpty || parsedSell == null) {
      errors['sellingPrice'] = 'Harga jual wajib diisi.';
    }

    if (errors.isNotEmpty) {
      setState(() {
        _fieldErrors = errors;
        _formError = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _formError = null;
    });

    try {
      final created = await ref.read(productRepositoryProvider).create(input, initialStock: parsedStock!);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Produk berhasil ditambahkan.'), behavior: SnackBarBehavior.floating),
        );
      if (context.canPop()) {
        context.pop(created);
      } else {
        context.go(AppRoutes.home);
      }
    } on DuplicateBarcodeException catch (e) {
      if (mounted) {
        final message = messageOf(e);
        setState(() {
          _fieldErrors = {'skuBarcode': message};
          _formError = message;
        });
      }
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _fieldErrors = e.fieldErrors;
          _formError = e.fieldErrors.isEmpty ? messageOf(e) : null;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _formError = messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_submitting;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.home)),
        title: const Text('Tambah Produk'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(child: ProductAppBarBadge(label: 'Baru')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (_formError != null) ...[
            FormErrorBanner(key: const Key('product-form-error'), message: _formError!),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(kRadius),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ProductBarcodeField(
                  label: 'Kode Barcode / SKU (Opsional)',
                  controller: _barcode,
                  error: _fieldErrors['skuBarcode'],
                  enabled: enabled,
                  onScan: _scanBarcode,
                  onChanged: (_) => _clearFieldError('skuBarcode'),
                ),
                const SizedBox(height: 14),
                ProductTextField(
                  fieldKey: const Key('product-name'),
                  label: 'Nama Produk *',
                  controller: _name,
                  hint: 'Contoh: Kopi Kapal Api 165gr',
                  error: _fieldErrors['name'],
                  enabled: enabled,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearFieldError('name'),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: AppColors.line),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ProductUnitDropdown(
                        label: 'Satuan *',
                        value: _unit,
                        error: _fieldErrors['unit'],
                        enabled: enabled,
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _unit = value;
                            _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('unit');
                            _formError = null;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ProductTextField(
                        fieldKey: const Key('product-initial-stock'),
                        label: 'Stok Awal *',
                        controller: _initialStock,
                        hint: '0',
                        error: _fieldErrors['initialStock'],
                        enabled: enabled,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                        onChanged: (_) => _clearFieldError('initialStock'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ProductTextField(
                  fieldKey: const Key('product-cost-price'),
                  label: 'Harga Modal (Opsional)',
                  controller: _costPrice,
                  hint: '0',
                  prefixText: 'Rp ',
                  error: _fieldErrors['costPrice'],
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  inputFormatters: const [RupiahInputFormatter()],
                  onChanged: (_) => _clearFieldError('costPrice'),
                ),
                const SizedBox(height: 14),
                ProductTextField(
                  fieldKey: const Key('product-selling-price'),
                  label: 'Harga Jual *',
                  controller: _sellingPrice,
                  hint: '0',
                  prefixText: 'Rp ',
                  error: _fieldErrors['sellingPrice'],
                  enabled: enabled,
                  highlight: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: const [RupiahInputFormatter()],
                  onChanged: (_) => _clearFieldError('sellingPrice'),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: const BoxDecoration(
            color: AppColors.white,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: FilledButton(
            key: const Key('product-save'),
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                  )
                : const Text('Simpan Produk'),
          ),
        ),
      ),
    );
  }
}
