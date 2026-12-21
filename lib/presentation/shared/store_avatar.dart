import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/presentation/shared/product_monogram.dart';

File? _resolveExistingLogo(String? logoPath) {
  if (logoPath == null || logoPath.trim().isEmpty) return null;
  try {
    final file = File(logoPath);
    return file.existsSync() ? file : null;
  } on Object {
    return null;
  }
}

/// Avatar logo toko lokal (offline-first) dengan fallback bersih ke monogram/inisial
/// saat logo belum diatur atau berkas lokal sudah tidak ada.
class StoreAvatar extends StatelessWidget {
  const StoreAvatar({
    required this.name,
    this.logoPath,
    this.size = 52,
    this.borderRadius = 14,
    this.circular = false,
    this.headerStyle = false,
    this.onTap,
    this.buttonKey,
    this.showEditIndicator = false,
    super.key,
  });

  final String name;
  final String? logoPath;
  final double size;
  final double borderRadius;
  final bool circular;
  final bool headerStyle;
  final VoidCallback? onTap;
  final Key? buttonKey;
  final bool showEditIndicator;

  Widget _buildFallback() {
    if (headerStyle) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: AppColors.white, shape: BoxShape.circle),
        child: Text(
          shortInitials(name),
          style: const TextStyle(color: AppColors.primaryText, fontSize: 12.5, fontWeight: FontWeight.w800),
        ),
      );
    }
    return ProductMonogram(name: name, size: size, borderRadius: circular ? size / 2 : borderRadius, twoLetter: true);
  }

  Widget _buildVisual() {
    final fallback = _buildFallback();
    final file = _resolveExistingLogo(logoPath);
    if (file == null) return fallback;

    final image = Image.file(
      file,
      key: const Key('store-avatar-image'),
      width: size,
      height: size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );

    if (circular) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: headerStyle ? Border.all(color: AppColors.white, width: 1.5) : null,
        ),
        child: ClipOval(child: image),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(borderRadius), child: image);
  }

  @override
  Widget build(BuildContext context) {
    final visual = Stack(
      clipBehavior: Clip.none,
      children: [
        _buildVisual(),
        if (showEditIndicator)
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.white, width: 2),
              ),
              child: const Icon(Icons.camera_alt_outlined, size: 11, color: AppColors.white),
            ),
          ),
      ],
    );

    if (onTap == null) return visual;

    return Semantics(
      button: true,
      label: 'Ubah foto profil toko',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: buttonKey,
          borderRadius: BorderRadius.circular(circular ? size / 2 : borderRadius),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget),
            child: Center(child: visual),
          ),
        ),
      ),
    );
  }
}
