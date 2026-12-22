import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/core/utils/thermal_print_generator.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';
import 'package:stokflow/presentation/history/history_providers.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/status_chip.dart';

/// Layar 08: Detail Transaksi (FR-17, FR-21). Gaya struk editorial bersih dengan status sinkronisasi
/// (aksi Coba lagi untuk FAILED), rincian barang yang dapat diketuk ke Detail Produk, dan metadata.
class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({required this.transactionId, super.key});

  final String transactionId;

  Future<void> _openThermalPrintSheet(BuildContext context, WidgetRef ref, StockTransaction tx) async {
    final session = ref.read(sessionProvider).value;
    if (session == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            key: const Key('thermal-receipt-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cetak Struk #${tx.number}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
              const SizedBox(height: 6),
              ListTile(
                key: const Key('print-receipt-58mm'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.print_outlined, size: 20, color: AppColors.primaryText),
                title: const Text(
                  'Struk Thermal 58mm (PDF)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Siap cetak ke printer thermal Bluetooth via RawBT / Print'),
                onTap: () => Navigator.of(sheetContext).pop('pdf58'),
              ),
              ListTile(
                key: const Key('print-receipt-80mm'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.print_outlined, size: 20, color: AppColors.ink),
                title: const Text(
                  'Struk Thermal 80mm (PDF)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                onTap: () => Navigator.of(sheetContext).pop('pdf80'),
              ),
              ListTile(
                key: const Key('print-receipt-escpos'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.bluetooth_outlined, size: 20, color: AppColors.ink),
                title: const Text(
                  'Payload ESC/POS 58mm (.bin)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Kirim langsung ke aplikasi printer thermal Bluetooth'),
                onTap: () => Navigator.of(sheetContext).pop('escpos'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    await _shareReceipt(context, ref, tx, session, choice);
  }

  Future<void> _shareReceipt(
    BuildContext context,
    WidgetRef ref,
    StockTransaction tx,
    AuthSession session,
    String choice,
  ) async {
    try {
      final safeNo = tx.number.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      if (choice == 'escpos') {
        final bytes = ThermalPrintGenerator.buildEscPosReceiptBytes(transaction: tx, session: session);
        await ref
            .read(reportSharerProvider)
            .shareFile(
              filename: 'struk_$safeNo.bin',
              bytes: bytes,
              mimeType: 'application/octet-stream',
              subject: 'Struk ESC/POS #${tx.number}',
            );
      } else {
        final width = choice == 'pdf80' ? 80 : 58;
        final bytes = await ThermalPrintGenerator.buildThermalReceiptPdf(
          transaction: tx,
          session: session,
          paperWidthMm: width,
        );
        await ref
            .read(reportSharerProvider)
            .shareFile(
              filename: 'struk_${safeNo}_${width}mm.pdf',
              bytes: bytes,
              mimeType: 'application/pdf',
              subject: 'Struk Thermal #${tx.number}',
            );
      }
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Struk siap dicetak / dibagikan.'), behavior: SnackBarBehavior.floating),
        );
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transaction = ref.watch(transactionDetailProvider(transactionId));
    final value = transaction.value;
    void onBack() => popOrGo(context, AppRoutes.history);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: const Text('Detail Transaksi'),
        actions: [
          if (value != null) ...[
            IconButton(
              key: const Key('detail-print-receipt'),
              tooltip: 'Cetak struk thermal',
              onPressed: () => _openThermalPrintSheet(context, ref, value),
              icon: const Icon(Icons.print_outlined, size: 21),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(child: SyncStatusChip(status: value.syncStatus, fontSize: 12, onDark: true)),
            ),
          ],
        ],
      ),
      body: transaction.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(messageOf(error))),
        data: (t) => t == null
            ? Center(
                child: Text(
                  'Transaksi tidak ditemukan.',
                  key: const Key('detail-not-found'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            : _DetailBody(transaction: t),
      ),
      bottomNavigationBar: value == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: OutlinedButton(
                  key: const Key('detail-back'),
                  onPressed: () => context.go(AppRoutes.history),
                  child: const Text('Kembali ke Riwayat'),
                ),
              ),
            ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.transaction});

  final StockTransaction transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    final session = ref.watch(sessionProvider).value;
    final canViewCost = session?.canViewCostPrice ?? true;
    final recordedBy = session != null && session.userId == t.createdBy
        ? '${session.userName} (${session.role.label})'
        : 'Pengguna lain';
    final sign = t.type.sign;
    final trimmedNotes = (t.notes ?? '').trim();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          color: AppColors.white,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.type.label,
                style: TextStyle(
                  color: t.type.textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '#${t.number}',
                key: const Key('detail-number'),
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${formatFullDateTime(t.transactionAt)} · $recordedBy',
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AppColors.line),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: AppMotion.duration(context, AppMotion.control),
                curve: AppMotion.easeOut,
                alignment: Alignment.topCenter,
                child: t.syncStatus != SyncStatus.synced
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _SyncAlertCard(transaction: t),
                      )
                    : const SizedBox.shrink(),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  'Rincian Barang (${t.itemCount} Item)',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
              ),
              _Card(
                children: [
                  for (var i = 0; i < t.items.length; i++) ...[
                    if (i > 0) const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: AppColors.line),
                    _ItemRow(
                      item: t.items[i],
                      type: t.type,
                      showCostPrice: canViewCost,
                      onTap: () => context.push(AppRoutes.product(t.items[i].productId)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              _Card(
                children: [
                  _InfoRow(
                    label: 'Total',
                    value: '${t.itemCount} Produk · $sign${t.totalQuantity} Unit',
                    valueWeight: FontWeight.w700,
                  ),
                  if (trimmedNotes.isNotEmpty) ...[
                    const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: AppColors.line),
                    _InfoRow(label: 'Catatan', value: trimmedNotes),
                  ],
                  const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: AppColors.line),
                  _SyncIdRow(id: t.id),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SyncAlertCard extends ConsumerWidget {
  const _SyncAlertCard({required this.transaction});

  final StockTransaction transaction;

  Future<void> _retryFailed(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(syncRepositoryProvider).retryFailed();
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageOf(e)), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transaction;
    final isFailed = t.syncStatus == SyncStatus.failed;
    final background = isFailed ? AppColors.errorTint : AppColors.pendingTint;
    final borderColor = isFailed ? AppColors.error.withValues(alpha: 0.28) : AppColors.pending.withValues(alpha: 0.35);
    final color = isFailed ? AppColors.error : AppColors.pendingText;
    final icon = isFailed ? Icons.error_outline : Icons.schedule;
    final message = isFailed
        ? 'Ditolak server: ${syncErrorMessage(t.syncErrorCode)}'
        : 'Menunggu sinkronisasi. Data aman di HP.';

    return Semantics(
      liveRegion: isFailed,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(kCardRadius),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(icon, color: color, size: 17),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    key: const Key('detail-sync-message'),
                    style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13, height: 1.35),
                  ),
                ),
              ],
            ),
            if (isFailed) ...[
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('detail-retry'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(kMinTouchTarget),
                  backgroundColor: AppColors.error,
                ),
                onPressed: () => _retryFailed(context, ref),
                child: const Text('Coba lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kCardRadius),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Column(children: children),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.type, required this.onTap, this.showCostPrice = true});

  final StockTransactionItem item;
  final TransactionType type;
  final VoidCallback onTap;
  final bool showCostPrice;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      hint: 'Lihat detail produk',
      child: InkWell(
        key: Key('detail-item-${item.productId}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                      ),
                      if (showCostPrice) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Modal ${formatRupiah(item.unitCostSnapshot)}/${item.unit}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.muted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${type.sign}${item.quantity} ${item.unit}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: type.textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueWeight = FontWeight.w500});

  final String label;
  final String value;
  final FontWeight valueWeight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 88, maxWidth: 112),
            child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: valueWeight,
                color: AppColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncIdRow extends StatelessWidget {
  const _SyncIdRow({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 88, maxWidth: 112),
            child: const Text('ID Sinkron', style: TextStyle(fontSize: 13, color: AppColors.muted)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              id,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          CopyableIconButton(
            key: const Key('detail-copy-sync-id'),
            value: id,
            tooltip: 'Salin ID sinkronisasi',
            copiedMessage: 'ID sinkronisasi disalin.',
          ),
        ],
      ),
    );
  }
}
