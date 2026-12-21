import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/dev/fakes/in_memory_product_repository.dart';
import 'package:stokflow/dev/fakes/in_memory_transaction_repository.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/history/history_screen.dart';
import 'package:stokflow/presentation/history/transaction_tile.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';

import '../../support/pump_app.dart';

void main() {
  // Data demo (urut sisip): t1 IN 2 produk (SYNCED), t2 OUT minyak (SYNCED), t3 OUT 2 produk (SYNCED),
  // t4 IN beras (PENDING), t5 OUT mie (FAILED).
  testWidgets('menampilkan satu baris per transaksi, terbaru dulu', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    final ids = h.backend.transactions.map((t) => t.id).toList();
    expect(find.byType(TransactionTile), findsNWidgets(5));
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey('tx-$id'))).dy;
    expect(top(ids[4]), lessThan(top(ids[3])));
    expect(top(ids[3]), lessThan(top(ids[2])));
    expect(top(ids[2]), lessThan(top(ids[1])));
    expect(top(ids[1]), lessThan(top(ids[0])));
  });

  testWidgets('transaksi multi-produk diringkas menjadi satu baris (FR-15)', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    expect(find.text('Kopi Susu Gula Aren 250ml +1 lainnya'), findsNWidgets(2));
    expect(find.text('-5 unit'), findsOneWidget);
    expect(find.text('+30 unit'), findsOneWidget);
    expect(find.text('-5 pcs'), findsOneWidget);
    expect(find.text('+4 pack'), findsOneWidget);
    expect(find.text('-2 dus'), findsOneWidget);
  });

  testWidgets('nomor memakai format [KODE]-[TAHUN]-[URUT6], dikelompokkan tanggal, dan titik status tampil', (
    tester,
  ) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    final numbers = h.backend.transactions.map((t) => t.number).toList();
    expect(numbers.first, matches(RegExp(r'^TMJ01-\d{4}-000001$')));
    expect(find.textContaining(numbers.last), findsOneWidget);
    expect(find.text('HARI INI'), findsOneWidget);
    expect(find.text('Tersinkron'), findsNWidgets(3));
    expect(find.text('Menunggu'), findsOneWidget);
    expect(find.text('Gagal'), findsOneWidget);
  });

  testWidgets('filter Masuk (IN), Keluar (OUT), dan Semua', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    await tester.tap(find.byKey(const Key('filter-in')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('filter-out')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(3));

    await tester.tap(find.byKey(const Key('filter-all')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(5));
  });

  testWidgets('belum ada transaksi: tampil pesan kosong sesuai filter aktif', (tester) async {
    final h = await pumpApp(tester, seeded: false);
    await h.openHistory();

    expect(find.byKey(const Key('history-empty')), findsOneWidget);
    expect(find.text('Belum ada transaksi.'), findsOneWidget);
    expect(find.byType(TransactionTile), findsNothing);

    await tester.tap(find.byKey(const Key('filter-in')));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada transaksi masuk.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('filter-out')));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada transaksi keluar.'), findsOneWidget);
  });

  group('indikator sinkronisasi', () {
    testWidgets('menampilkan jumlah menunggu dan gagal, dengan aksi Coba lagi', (tester) async {
      final h = await pumpApp(tester);
      await h.openHistory();

      expect(find.text('1 menunggu sinkron • 1 gagal'), findsOneWidget);
      expect(find.byKey(const Key('sync-retry')), findsOneWidget);
    });

    testWidgets('Coba lagi mengirim ulang yang gagal; indikator hilang saat semua tersinkron', (tester) async {
      final h = await pumpApp(tester);
      await h.openHistory();

      await tester.tap(find.byKey(const Key('sync-retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sync-status-line')), findsNothing);
      expect(find.text('Gagal'), findsNothing);
      expect(find.text('Tersinkron'), findsNWidgets(5));
    });

    testWidgets('Sinkronkan mengirim yang Menunggu, yang Gagal tetap menunggu Coba lagi', (tester) async {
      final h = await pumpApp(tester);
      await h.openHistory();

      await tester.tap(find.byKey(const Key('sync-now')));
      await tester.pumpAndSettle();

      expect(find.text('Menunggu'), findsNothing);
      expect(find.text('Gagal'), findsOneWidget);
      expect(find.text('1 gagal'), findsOneWidget);
    });
  });

  testWidgets('mengetuk baris membuka detail transaksi', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();
    final last = h.backend.transactions.last;

    await tester.tap(find.byKey(ValueKey('tx-${last.id}')));
    await tester.pumpAndSettle();

    expect(find.text('Detail Transaksi'), findsOneWidget);
    expect(find.byKey(const Key('detail-number')), findsOneWidget);
  });

  testWidgets('tombol Scan di navigasi bawah menampilkan label Scan dan membuka layar scanner', (tester) async {
    await pumpApp(tester);

    expect(find.text('Scan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-scan')));
    await tester.pumpAndSettle();

    expect(find.byType(ScannerScreen), findsOneWidget);
    expect(find.text('Scan Barcode'), findsOneWidget);
  });

  testWidgets('pagination menampilkan 50 transaksi awal lalu Muat lebih banyak memuat seluruh 55 transaksi (FR-21)', (
    tester,
  ) async {
    final h = await pumpApp(tester, seeded: false);
    final products = InMemoryProductRepository(h.backend, h.backend.requireSession);
    final transactions = InMemoryTransactionRepository(h.backend, h.backend.requireSession);

    final product = await products.create(
      const ProductInput(name: 'Gula Pasir 1kg', unit: 'kg', sellingPrice: 18000, costPrice: 15000),
      initialStock: 100,
    );

    final baseTime = DateTime.utc(2026, 1, 1, 8);
    final ids = <String>[];
    for (var i = 0; i < 55; i++) {
      final tx = await withClock(
        Clock.fixed(baseTime.add(Duration(minutes: i))),
        () => transactions.createTransaction(
          NewTransaction(
            type: TransactionType.stockIn,
            items: [NewTransactionItem(productId: product.id, quantity: 1)],
          ),
        ),
      );
      ids.add(tx.id);
    }

    await h.openHistory();

    final historyListFinder = find.descendant(of: find.byType(HistoryScreen), matching: find.byType(ListView));
    final historyScrollable = find.descendant(of: historyListFinder, matching: find.byType(Scrollable));

    // Halaman pertama: 50 transaksi dalam 1 grup tanggal (`1 JAN 2026`) + tombol Muat lebih banyak.
    expect(find.text('1 JAN 2026'), findsOneWidget);
    expect(find.byType(TransactionTile), findsNWidgets(50));
    expect(find.byKey(ValueKey('tx-${ids.last}')), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('history-load-more')), 400, scrollable: historyScrollable);
    await tester.pumpAndSettle();

    final loadMore = find.byKey(const Key('history-load-more'));
    expect(loadMore, findsOneWidget);
    expect(find.text('Muat lebih banyak'), findsOneWidget);
    expect(tester.getSize(loadMore).height, greaterThanOrEqualTo(kMinTouchTarget));
    // Transaksi ke-50 terbaru (ids[5]) tampil; transaksi ke-51 (ids[4]) dan terlama (ids[0]) belum dimuat.
    expect(find.byKey(ValueKey('tx-${ids[5]}')), findsOneWidget);
    expect(find.byKey(ValueKey('tx-${ids[4]}')), findsNothing);
    expect(find.byKey(ValueKey('tx-${ids.first}')), findsNothing);

    await tester.tap(loadMore);
    await tester.pumpAndSettle();

    // Setelah dimuat semua: 55 transaksi, tombol Muat lebih banyak hilang.
    expect(find.byKey(const Key('history-load-more')), findsNothing);
    expect(find.byType(TransactionTile), findsNWidgets(55));

    await tester.scrollUntilVisible(find.byKey(ValueKey('tx-${ids.first}')), 300, scrollable: historyScrollable);
    expect(find.byKey(ValueKey('tx-${ids.first}')), findsOneWidget);

    // Mengganti filter mereset batas pagination kembali ke 50 transaksi.
    await tester.tap(find.byKey(const Key('filter-in')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(50));
  });

  testWidgets('pencarian lokal dan filter preset tanggal menyaring riwayat dan mendukung Reset Filter', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    await tester.enterText(find.byKey(const Key('history-search')), 'Beras');
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsOneWidget);

    await tester.tap(find.byKey(const Key('history-search-clear')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(5));

    await tester.enterText(find.byKey(const Key('history-search')), 'tidak-ada-transaksi');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-reset-filter')), findsOneWidget);

    await tester.tap(find.byKey(const Key('history-reset-filter')));
    await tester.pumpAndSettle();
    expect(find.byType(TransactionTile), findsNWidgets(5));

    await tester.tap(find.byKey(const Key('history-date-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('date-preset-today')));
    await tester.pumpAndSettle();
    expect(find.text('Hari Ini'), findsOneWidget);
  });

  testWidgets('bottom sheet Filter Tanggal tampil di root navigator menutupi navigasi bawah', (tester) async {
    final h = await pumpApp(tester);
    await h.openHistory();

    await tester.tap(find.byKey(const Key('history-date-filter')));
    await tester.pumpAndSettle();

    expect(find.text('Filter Tanggal Transaksi'), findsOneWidget);
    // Karena memakai useRootNavigator: true, sheet duduk di atas AppBottomBar (posisi bawah menyentuh tepi layar).
    final sheetBottom = tester.getBottomLeft(find.byType(BottomSheet)).dy;
    final barTop = tester.getTopLeft(find.byKey(const Key('nav-home'))).dy;
    expect(sheetBottom, greaterThan(barTop));
  });
}
