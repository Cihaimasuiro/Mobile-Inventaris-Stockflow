import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';

/// Daftar satuan standar produk untuk UMKM.
const List<String> kProductUnits = ['pcs', 'dus', 'kg', 'pack', 'botol', 'box', 'liter', 'unit'];

/// Format bilangan bulat Rupiah tanpa simbol untuk isi input (`14500` -> `14.500`).
String formatRupiahInput(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : '$buffer';
}

/// Parsing teks input Rupiah (mis. `14.500`, `Rp 14.500`, `14500`) menjadi int.
/// Mengembalikan `null` bila kosong atau bukan bilangan bulat valid.
int? parseRupiahInput(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[Rr][Pp]|\s|\.|,'), '').trim();
  if (cleaned.isEmpty) return null;
  return int.tryParse(cleaned);
}

/// Parsing teks stok awal menjadi bilangan bulat. `null` bila kosong/tidak valid.
int? parseStockInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  return int.tryParse(trimmed);
}

/// Monogram 1-2 huruf kapital untuk badge produk di header detail.
String productMonogram(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}

/// Formatter input angka Rupiah dengan pemisah ribuan titik (`14500` -> `14.500`).
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter();

  static const int _maxDigits = 12;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return TextEditingValue.empty;

    final limited = digitsOnly.length > _maxDigits ? digitsOnly.substring(0, _maxDigits) : digitsOnly;
    final parsed = int.tryParse(limited);
    if (parsed == null) return oldValue;

    final formatted = formatRupiahInput(parsed);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Badge status tipis di sisi kanan AppBar (`Baru`, `Mode Edit`).
class ProductAppBarBadge extends StatelessWidget {
  const ProductAppBarBadge({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: AppColors.primaryTint, borderRadius: BorderRadius.circular(20)),
      child: Text(
        label,
        style: const TextStyle(color: AppColors.primaryText, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Banner error form inline (kesalahan bisnis/validasi server/duplikat barcode).
class ProductFormErrorBanner extends StatelessWidget {
  const ProductFormErrorBanner({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('product-form-error'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.errorTint, borderRadius: BorderRadius.circular(kRadius)),
      child: Text(
        message,
        style: const TextStyle(color: AppColors.error, fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Label standar untuk setiap field form produk.
class ProductFormLabel extends StatelessWidget {
  const ProductFormLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
    );
  }
}

/// Input teks berlabel dengan gaya minimalis StokFlow.
class ProductTextField extends StatelessWidget {
  const ProductTextField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    this.error,
    this.hint,
    this.prefixText,
    this.enabled = true,
    this.highlight = false,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final String? error;
  final String? hint;
  final String? prefixText;
  final bool enabled;
  final bool highlight;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final highlightBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(kRadius),
      borderSide: const BorderSide(color: AppColors.primaryLine),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductFormLabel(label),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          autocorrect: false,
          enableSuggestions: false,
          style: TextStyle(
            fontSize: 15,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
            color: !enabled
                ? AppColors.muted
                : highlight
                ? AppColors.primaryText
                : AppColors.ink,
          ),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefixText,
            prefixStyle: TextStyle(
              fontSize: 15,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
              color: !enabled
                  ? AppColors.muted
                  : highlight
                  ? AppColors.primaryText
                  : AppColors.inkSoft,
            ),
            errorText: error,
            fillColor: !enabled
                ? AppColors.surfaceAlt
                : highlight
                ? AppColors.primarySoft
                : AppColors.white,
            enabledBorder: highlight && enabled ? highlightBorder : null,
          ),
        ),
      ],
    );
  }
}

/// Input Kode Barcode / SKU beserta tombol Scan hijau sejajar.
class ProductBarcodeField extends StatelessWidget {
  const ProductBarcodeField({
    required this.label,
    required this.controller,
    required this.onScan,
    this.error,
    this.enabled = true,
    this.onChanged,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onScan;
  final String? error;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductFormLabel(label),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('product-barcode'),
                controller: controller,
                enabled: enabled,
                textInputAction: TextInputAction.next,
                onChanged: onChanged,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: 'Contoh: 8992761134011',
                  errorText: error,
                  fillColor: enabled ? AppColors.white : AppColors.surfaceAlt,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: kControlHeight,
              child: FilledButton(
                key: const Key('product-scan-barcode'),
                onPressed: enabled ? onScan : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, kControlHeight),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: const Text('Scan'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dropdown pilihan satuan produk. Menjaga target sentuh minimal 44 dp dan aman terhadap satuan kustom.
class ProductUnitDropdown extends StatelessWidget {
  const ProductUnitDropdown({
    required this.label,
    required this.value,
    required this.onChanged,
    this.error,
    this.enabled = true,
    super.key,
  });

  final String label;
  final String value;
  final ValueChanged<String?> onChanged;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final options = <String>[if (value.isNotEmpty && !kProductUnits.contains(value)) value, ...kProductUnits];
    final effectiveValue = options.contains(value) ? value : options.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductFormLabel(label),
        const SizedBox(height: 6),
        InputDecorator(
          decoration: InputDecoration(
            errorText: error,
            filled: true,
            fillColor: enabled ? AppColors.white : AppColors.surfaceAlt,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('product-unit'),
              value: effectiveValue,
              isExpanded: true,
              itemHeight: kControlHeight,
              icon: Icon(Icons.keyboard_arrow_down, color: enabled ? AppColors.inkSoft : AppColors.subtle),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: enabled ? AppColors.ink : AppColors.muted,
              ),
              items: [for (final unit in options) DropdownMenuItem<String>(value: unit, child: Text(unit))],
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ),
      ],
    );
  }
}
