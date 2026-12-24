import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/domain/entities/enums.dart';

/// Gaya semantik status sinkronisasi: Tersinkron (emerald), Menunggu (amber), Gagal (crimson).
extension SyncStatusStyle on SyncStatus {
  String get label => switch (this) {
    SyncStatus.synced => 'Tersinkron',
    SyncStatus.pending => 'Menunggu',
    SyncStatus.failed => 'Gagal',
  };

  Color get dotColor => switch (this) {
    SyncStatus.synced => AppColors.primary,
    SyncStatus.pending => AppColors.pending,
    SyncStatus.failed => AppColors.error,
  };

  Color get textColor => switch (this) {
    SyncStatus.synced => AppColors.primaryText,
    SyncStatus.pending => AppColors.pendingText,
    SyncStatus.failed => AppColors.error,
  };

  Color get tint => switch (this) {
    SyncStatus.synced => AppColors.primaryTint,
    SyncStatus.pending => AppColors.pendingTint,
    SyncStatus.failed => AppColors.errorTint,
  };
}

/// Indikator titik + label status sinkronisasi yang tenang (mendukung varian `onDark` untuk AppBar hijau).
class SyncStatusChip extends StatelessWidget {
  const SyncStatusChip({required this.status, this.fontSize = 12, this.onDark = false, super.key});

  final SyncStatus status;
  final double fontSize;

  /// Jika `true`, tampil sebagai pill putih bersih di atas AppBar hijau Gojek.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: status.dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            status.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: status.textColor, fontSize: fontSize, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );

    return Semantics(
      label: 'Status sinkronisasi: ${status.label}',
      child: onDark
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(999)),
              child: row,
            )
          : row,
    );
  }
}

/// Warna dan tanda jenis transaksi: masuk = emerald (+), keluar = terracotta (-).
extension TransactionTypeStyle on TransactionType {
  bool get isIn => this == TransactionType.stockIn;

  String get sign => isIn ? '+' : '-';

  String get label => isIn ? 'BARANG MASUK' : 'BARANG KELUAR';

  Color get color => isIn ? AppColors.primary : AppColors.out;

  /// Latar tombol berteks putih; lebih gelap dari [color] agar kontrasnya memenuhi WCAG AA (4,5:1).
  Color get actionColor => isIn ? AppColors.primaryDark : AppColors.outText;

  Color get textColor => isIn ? AppColors.primaryText : AppColors.outText;

  Color get tint => isIn ? AppColors.primaryTint : AppColors.outTint;
}
