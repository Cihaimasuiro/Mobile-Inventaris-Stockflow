import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/history/history_screen.dart';

import '../../support/pump_app.dart';

void main() {
  // Data demo (urut sisip): t3 OUT 2 produk SYNCED (catatan "Pelanggan tetap"), t5 OUT mie FAILED.
  Future<AppHarness> openDetail(WidgetTester tester, int index) async {
    final h = await pumpApp(tester);
    h.router.go(AppRoutes.transaction(h.backend.transactions[index].id));
    await tester.pumpAndSettle();
    return h;
  }

  testWidgets('transaksi SYNCED: struk editorial bersih, rincian barang, modal, total, pencatat, ID sinkron', (
    tester,
  ) async {
    final h = await openDetail(tester, 2);
    final t = h.backend.transactions[2];

    expect(find.text('Detail Transaksi'), findsOneWidget);
    expect(find.text('BARANG KELUAR'), findsOneWidget);
    expect(find.text('#${t.number}'), findsOneWidget);
    expect(find.text('Tersinkron'), findsOneWidget);
    expect(find.byKey(const Key('detail-sync-message')), findsNothing);
    expect(find.text('ID Sinkron'), findsOneWidget);
    expect(find.text(t.id), findsOneWidget);

    expect(find.text('Rincian Barang (2 Item)'), findsOneWidget);
    expect(find.text('Kopi Susu Gula Aren 250ml'), findsOneWidget);
    expect(find.text('Modal Rp 8.500/pcs'), findsOneWidget);
    expect(find.text('Gula Pasir 1kg'), findsOneWidget);
    expect(find.text('Modal Rp 15.000/kg'), findsOneWidget);
    expect(find.text('-3 pcs'), findsOneWidget);
    expect(find.text('-2 kg'), findsOneWidget);

    expect(find.text('Pelanggan tetap'), findsOneWidget);
    expect(find.text('2 Produk · -5 Unit'), findsOneWidget);
    expect(find.textContaining('Budi Santoso (Owner)'), findsOneWidget);
  });

  testWidgets('transaksi masuk memakai tanda + dan label BARANG MASUK', (tester) async {
    await openDetail(tester, 0);

    expect(find.text('BARANG MASUK'), findsOneWidget);
    expect(find.text('+10 pcs'), findsOneWidget);
    expect(find.text('+20 pcs'), findsOneWidget);
    expect(find.text('Restock mingguan'), findsOneWidget);
    expect(find.text('2 Produk · +30 Unit'), findsOneWidget);
  });

  testWidgets('transaksi PENDING menjelaskan data aman di HP dan tanpa tombol Coba lagi', (tester) async {
    await openDetail(tester, 3);

    expect(find.text('Menunggu'), findsOneWidget);
    expect(find.text('Menunggu sinkronisasi. Data aman di HP.'), findsOneWidget);
    expect(find.byKey(const Key('detail-retry')), findsNothing);
  });

  testWidgets('transaksi FAILED menampilkan alasan server dan Coba lagi mengirim ulang', (tester) async {
    await openDetail(tester, 4);

    expect(find.text('Ditolak server: Stok di server tidak mencukupi.'), findsOneWidget);
    expect(find.text('Gagal'), findsOneWidget);

    final retryBtn = find.byKey(const Key('detail-retry'));
    await tester.ensureVisible(retryBtn);
    await tester.tap(retryBtn);
    // Layar detail tidak punya animasi, jadi pumpAndSettle tidak menunggu timer sync fake (300 ms).
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Tersinkron'), findsOneWidget);
    expect(find.byKey(const Key('detail-sync-message')), findsNothing);
    expect(find.byKey(const Key('detail-retry')), findsNothing);
  });

  testWidgets('Kembali ke Riwayat membuka daftar riwayat walau dibuka dari Beranda', (tester) async {
    final h = await pumpApp(tester);
    final txId = h.backend.transactions[2].id;
    // Simulasikan membuka Detail Transaksi setelah simpan transaksi dari Beranda (push di atas /home).
    unawaited(h.router.push(AppRoutes.transaction(txId)));
    await tester.pumpAndSettle();

    final back = find.byKey(const Key('detail-back'));
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();

    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation, AppRoutes.history);
  });

  testWidgets('tombol salin ID Sinkron menyalin UUID ke clipboard dan menampilkan konfirmasi centang', (tester) async {
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final h = await openDetail(tester, 2);
    final expectedId = h.backend.transactions[2].id;

    final copyBtn = find.byKey(const Key('detail-copy-sync-id'));
    await tester.ensureVisible(copyBtn);
    await tester.tap(copyBtn);
    await tester.pump();

    expect(copiedText, expectedId);
    expect(find.descendant(of: copyBtn, matching: find.byIcon(Icons.check)), findsOneWidget);
    expect(find.text('ID sinkronisasi disalin.'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.descendant(of: copyBtn, matching: find.byIcon(Icons.copy_outlined)), findsOneWidget);
  });

  testWidgets('id tidak dikenal menampilkan pesan, bukan crash', (tester) async {
    final h = await pumpApp(tester);

    h.router.go(AppRoutes.transaction('tidak-ada'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detail-not-found')), findsOneWidget);
  });

  testWidgets('mengetuk baris barang menavigasi ke Detail Produk (Layar 07)', (tester) async {
    final h = await openDetail(tester, 2);
    final item = h.backend.transactions[2].items.first;

    final itemRow = find.byKey(Key('detail-item-${item.productId}'));
    expect(itemRow, findsOneWidget);
    expect(tester.getSize(itemRow).height, greaterThanOrEqualTo(kMinTouchTarget));

    await tester.tap(itemRow);
    await tester.pumpAndSettle();

    expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation, AppRoutes.product(item.productId));
    expect(find.byType(ProductDetailScreen), findsOneWidget);
    expect(tester.widget<ProductDetailScreen>(find.byType(ProductDetailScreen)).productId, item.productId);
    expect(find.text('Detail Produk'), findsOneWidget);
    expect(find.text(item.productName), findsWidgets);
  });

  testWidgets('tidak overflow pada ukuran sempit 320x568', (tester) async {
    final h = await pumpApp(tester);
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    h.router.go(AppRoutes.transaction(h.backend.transactions[2].id));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
