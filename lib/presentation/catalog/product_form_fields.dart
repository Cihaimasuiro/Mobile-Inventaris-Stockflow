import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/category.dart';

final _savedCategoryOptionsProvider = StreamProvider.autoDispose<List<ProductCategory>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchCategories(),
);

/// Daftar satuan standar produk untuk UMKM.
const List<String> kProductUnits = ['pcs', 'dus', 'kg', 'pack', 'botol', 'box', 'liter', 'unit'];

/// Saran kategori produk UMKM (pengguna juga dapat mengetik kategori kustom).
const List<String> kProductCategories = [
  'Makanan',
  'Minuman',
  'Sembako',
  'Kebersihan',
  'ATK',
  'Rumah Tangga',
  'Lainnya',
];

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

/// Formatter input angka Rupiah dengan pemisah ribuan titik (`14500` -> `14.500`),
/// batas aman 9 digit (`<= 999.999.999`), serta menjaga posisi kursor relatif terhadap digit
/// ketika mengedit di tengah angka.
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter();

  static const int maxDigits = 9;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final oldDigits = oldValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final rawDigits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (rawDigits.isEmpty) return TextEditingValue.empty;

    if (rawDigits.length > maxDigits && oldDigits.length >= maxDigits && rawDigits.length > oldDigits.length) {
      return oldValue;
    }

    final limited = rawDigits.length > maxDigits ? rawDigits.substring(0, maxDigits) : rawDigits;
    final parsed = int.tryParse(limited);
    if (parsed == null) return oldValue;

    final formatted = formatRupiahInput(parsed);
    final offset = _computeCursorOffset(newValue: newValue, limited: limited, parsed: parsed, formatted: formatted);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static int _computeCursorOffset({
    required TextEditingValue newValue,
    required String limited,
    required int parsed,
    required String formatted,
  }) {
    final extent = newValue.selection.extentOffset;
    if (!newValue.selection.isValid || extent < 0) return formatted.length;

    final clampedExtent = extent.clamp(0, newValue.text.length);
    var rawDigitsBeforeCursor = 0;
    for (var i = 0; i < clampedExtent; i++) {
      final code = newValue.text.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) rawDigitsBeforeCursor++;
    }

    final normalizedDigits = parsed.toString();
    final strippedLeadingZeros = limited.length - normalizedDigits.length;
    final targetDigits = (rawDigitsBeforeCursor - strippedLeadingZeros).clamp(0, normalizedDigits.length);
    if (targetDigits == 0) return 0;

    var seenDigits = 0;
    for (var i = 0; i < formatted.length; i++) {
      final code = formatted.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) {
        seenDigits++;
        if (seenDigits == targetDigits) return i + 1;
      }
    }
    return formatted.length;
  }
}

/// Badge status tipis di sisi kanan AppBar (`Baru`, `Mode Edit`, `Diarsipkan`).
class ProductAppBarBadge extends StatelessWidget {
  const ProductAppBarBadge({required this.label, this.muted = false, super.key});

  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: muted ? AppColors.surfaceAlt : AppColors.primaryTint,
        borderRadius: BorderRadius.circular(20),
        border: muted ? Border.all(color: AppColors.line) : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          color: muted ? AppColors.inkSoft : AppColors.primaryText,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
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
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted),
    );
  }
}

/// Input teks berlabel dengan gaya Calm Editorial Utility.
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
    this.boldValue = false,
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
  final bool boldValue;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final highlightBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(kRadius),
      borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
    );
    final isNumeric = keyboardType == TextInputType.number;
    final emphasize = highlight || boldValue;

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
            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: isNumeric ? const [FontFeature.tabularFigures()] : null,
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
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
              color: !enabled
                  ? AppColors.muted
                  : highlight
                  ? AppColors.primaryText
                  : AppColors.ink,
            ),
            errorText: error,
            errorMaxLines: 2,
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

/// Input Kode Barcode / SKU beserta tombol Scan sejajar (outlined atau solid emerald).
class ProductBarcodeField extends StatelessWidget {
  const ProductBarcodeField({
    required this.label,
    required this.controller,
    required this.onScan,
    this.error,
    this.enabled = true,
    this.outlinedScan = false,
    this.onChanged,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onScan;
  final String? error;
  final bool enabled;
  final bool outlinedScan;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scanChild = const Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(Icons.qr_code_scanner, size: 18), SizedBox(width: 6), Text('Scan')],
    );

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
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: enabled ? AppColors.ink : AppColors.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  hintText: 'Contoh: 8992761134011',
                  errorText: error,
                  errorMaxLines: 2,
                  fillColor: enabled ? AppColors.white : AppColors.surfaceAlt,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: kControlHeight,
              child: outlinedScan
                  ? OutlinedButton(
                      key: const Key('product-scan-barcode'),
                      onPressed: enabled ? onScan : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(88, kControlHeight),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        backgroundColor: enabled ? AppColors.primarySoft : AppColors.surfaceAlt,
                        foregroundColor: enabled ? AppColors.primaryText : AppColors.muted,
                        side: BorderSide(color: enabled ? AppColors.primary : AppColors.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius)),
                        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      child: scanChild,
                    )
                  : FilledButton(
                      key: const Key('product-scan-barcode'),
                      onPressed: enabled ? onScan : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(88, kControlHeight),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      child: scanChild,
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

/// Input kategori produk (opsional) ringkas satu baris + tombol Pilih kategori toko & saran UMKM.
class ProductCategoryField extends ConsumerWidget {
  const ProductCategoryField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.error,
    this.enabled = true,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String? error;
  final bool enabled;

  List<String> _mergeOptions(List<ProductCategory> saved) {
    final seen = <String>{};
    final result = <String>[];
    for (final cat in saved) {
      final clean = cat.name.trim();
      if (clean.isNotEmpty && seen.add(clean.toLowerCase())) {
        result.add(clean);
      }
    }
    for (final preset in kProductCategories) {
      if (seen.add(preset.toLowerCase())) {
        result.add(preset);
      }
    }
    return result;
  }

  Future<void> _openPresets(BuildContext context, List<String> options) async {
    final current = controller.text.trim().toLowerCase();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Pilih Kategori Produk',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: const Text('Tanpa Kategori', style: TextStyle(fontSize: 14.5, color: AppColors.muted)),
                      trailing: current.isEmpty ? const Icon(Icons.check, size: 18, color: AppColors.primary) : null,
                      onTap: () => Navigator.of(sheetContext).pop(''),
                    ),
                    for (final preset in options)
                      ListTile(
                        key: Key('product-category-preset-${preset.toLowerCase().replaceAll(' ', '-')}'),
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        title: Text(
                          preset,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: current == preset.toLowerCase() ? FontWeight.w700 : FontWeight.w500,
                            color: current == preset.toLowerCase() ? AppColors.primaryText : AppColors.ink,
                          ),
                        ),
                        trailing: current == preset.toLowerCase()
                            ? const Icon(Icons.check, size: 18, color: AppColors.primary)
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(preset),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null) return;
    controller.text = chosen;
    onChanged(chosen);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savedCategories = ref.watch(_savedCategoryOptionsProvider).value ?? const <ProductCategory>[];
    final options = _mergeOptions(savedCategories);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductFormLabel(label),
        const SizedBox(height: 6),
        TextField(
          key: const Key('product-category'),
          controller: controller,
          enabled: enabled,
          textInputAction: TextInputAction.next,
          onChanged: onChanged,
          autocorrect: false,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: enabled ? AppColors.ink : AppColors.muted),
          decoration: InputDecoration(
            hintText: 'Contoh: Minuman',
            errorText: error,
            errorMaxLines: 2,
            fillColor: enabled ? AppColors.white : AppColors.surfaceAlt,
            suffixIcon: enabled
                ? IconButton(
                    key: const Key('product-category-pick'),
                    tooltip: 'Pilih kategori',
                    onPressed: () => _openPresets(context, options),
                    icon: const Icon(Icons.keyboard_arrow_down, color: AppColors.inkSoft, size: 20),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
