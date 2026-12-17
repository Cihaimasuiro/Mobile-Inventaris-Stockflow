import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';

/// Satu baris per TRANSAKSI (bukan per produk): satu transaksi bisa berisi banyak produk (FR-15).
/// Satu item: nama produk dan `-5 pcs`. Banyak item: `Nama +N lainnya` dan `-7 unit`.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.transaction,
    required this.onTap,
    this.grouped = false,
    this.borderRadius,
    super.key,
  });

  final StockTransaction transaction;
  final VoidCallback onTap;

  /// Jika `true`, tampil sebagai baris flat di dalam kontainer grup per tanggal.
  final bool grouped;

  /// Radius khusus untuk baris pertama/terakhir di dalam kontainer grup.
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final first = t.items.isEmpty ? null : t.items.first;
    final title = first == null
        ? '-'
        : t.itemCount == 1
        ? first.productName
        : '${first.productName} +${t.itemCount - 1} lainnya';
    final quantity = first == null
        ? ''
        : t.itemCount == 1
        ? '${t.type.sign}${first.quantity} ${first.unit}'
        : '${t.type.sign}${t.totalQuantity} unit';
    final timeLabel = grouped ? formatClockTime(t.transactionAt) : formatTransactionTime(t.transactionAt);
    final effectiveRadius = borderRadius ?? BorderRadius.circular(kRadius);

    final content = InkWell(
      borderRadius: effectiveRadius,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 74),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: t.type.tint, shape: BoxShape.circle),
                  child: Icon(t.type.isIn ? Icons.arrow_downward : Icons.arrow_upward, color: t.type.color, size: 18),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          quantity,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: t.type.textColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${t.number} · $timeLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SyncStatusChip(status: t.syncStatus),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (grouped) {
      return Material(type: MaterialType.transparency, child: content);
    }

    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: effectiveRadius,
        side: const BorderSide(color: AppColors.line),
      ),
      child: content,
    );
  }
}
