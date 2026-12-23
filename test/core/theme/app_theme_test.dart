import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';

void main() {
  final theme = buildAppTheme();

  test('warna utama dan barang keluar mengikuti palet Gojek Hijau', () {
    expect(theme.colorScheme.primary, const Color(0xFF00AA13));
    expect(theme.colorScheme.secondary, const Color(0xFFE8501A));
    expect(AppColors.ink, const Color(0xFF1C1F1D));
    expect(AppColors.canvas, const Color(0xFFF5F7F6));
  });

  test('target sentuh tombol dan field minimal 44 dp (AGENTS.md)', () {
    expect(kMinTouchTarget, greaterThanOrEqualTo(44));
    expect(theme.filledButtonTheme.style!.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(44));
    expect(theme.outlinedButtonTheme.style!.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(44));
    expect(theme.textButtonTheme.style!.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(44));
  });

  test('teks putih pada tombol utama memenuhi kontras WCAG AA (4,5:1)', () {
    final background = theme.filledButtonTheme.style!.backgroundColor?.resolve({}) ?? theme.colorScheme.primary;
    expect(1.05 / (background.computeLuminance() + 0.05), greaterThanOrEqualTo(4.5));
  });

  test('latar aplikasi memakai kanvas abu muda dari mockup', () {
    expect(theme.scaffoldBackgroundColor, AppColors.canvas);
  });
}
