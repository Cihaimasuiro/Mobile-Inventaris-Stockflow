import 'dart:convert';

import 'package:excel/excel.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/utils/report_exporter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

Product _sampleProduct({
  String id = 'p-1',
  String name = 'Kopi Susu 250ml',
  String? barcode = '8992753123456',
  String? category = 'Minuman',
  int cost = 8500,
  int sell = 15000,
  int stock = 10,
}) => Product(
  id: id,
  businessId: 'biz-1',
  skuBarcode: barcode,
  name: name,
  category: category,
  unit: 'pcs',
  costPrice: cost,
  sellingPrice: sell,
  currentStock: stock,
  status: ProductStatus.active,
  syncStatus: SyncStatus.synced,
  createdAt: DateTime.utc(2026, 12, 18),
  updatedAt: DateTime.utc(2026, 12, 18),
);

StockTransaction _sampleTx({
  String id = 'tx-1',
  String number = 'TMJ01-2026-000001',
  TransactionType type = TransactionType.stockIn,
  String? notes = 'Restock mingguan',
  int qty = 4,
  int unitCost = 8500,
}) => StockTransaction(
  id: id,
  businessId: 'biz-1',
  number: number,
  type: type,
  notes: notes,
  createdBy: 'u-1',
  transactionAt: DateTime.utc(2026, 12, 18, 10, 30),
  createdAt: DateTime.utc(2026, 12, 18, 10, 30),
  syncStatus: SyncStatus.synced,
  items: [
    StockTransactionItem(
      id: 'it-$id',
      productId: 'p-1',
      productName: 'Kopi Susu 250ml',
      unit: 'pcs',
      quantity: qty,
      unitCostSnapshot: unitCost,
    ),
  ],
);

String _sheetTextDump(xl.Sheet sheet) {
  final buffer = StringBuffer();
  for (final row in sheet.rows) {
    for (final cell in row) {
      if (cell?.value != null) {
        buffer.writeln(cell!.value.toString());
      }
    }
  }
  return buffer.toString();
}

void main() {
  final now = DateTime(2026, 12, 21, 11, 5);

  group('buildReportFilename & sanitizeSpreadsheetText', () {
    test('membentuk nama berkas sesuai ekstensi tiap format', () {
      expect(buildReportFilename('stok', now, ReportExportFormat.csv), 'stokflow-stok-20261221-1105.csv');
      expect(buildReportFilename('stok', now, ReportExportFormat.excel), 'stokflow-stok-20261221-1105.xlsx');
      expect(buildReportFilename('transaksi', now, ReportExportFormat.pdf), 'stokflow-transaksi-20261221-1105.pdf');
    });

    test('menetralkan karakter awal formula spreadsheet (OWASP CWE-1236)', () {
      expect(sanitizeSpreadsheetText('=CMD("calc")'), '\'=CMD("calc")');
      expect(sanitizeSpreadsheetText('+1+2'), "'+1+2");
      expect(sanitizeSpreadsheetText('-SUM(A1)'), "'-SUM(A1)");
      expect(sanitizeSpreadsheetText('@IMPORTXML()'), "'@IMPORTXML()");
      expect(sanitizeSpreadsheetText('Produk Normal'), 'Produk Normal');
    });
  });

  group('Laporan Posisi Stok (CSV, Excel .xlsx, PDF)', () {
    test('Excel (.xlsx) valid, ter-decode bersih, aman formula injection, dan hormati RBAC costPrice', () async {
      final products = [
        _sampleProduct(name: '=CMD("evil")', cost: 98765, sell: 150000, stock: 5),
        _sampleProduct(id: 'p-2', name: 'Beras 5kg', category: 'Sembako', cost: 62000, sell: 70000, stock: 12),
      ];

      // 1. Mode OWNER (includeCostPrice = true)
      final ownerFile = await buildStockReportFile(
        products,
        format: ReportExportFormat.excel,
        generatedAt: now,
        businessName: 'Toko Maju Jaya',
        businessCode: 'TMJ01',
        includeCostPrice: true,
      );
      expect(ownerFile.filename, endsWith('.xlsx'));
      expect(ownerFile.mimeType, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      // Header ZIP (.xlsx) selalu diawali 'PK'
      expect(ownerFile.bytes.take(2).toList(), [0x50, 0x4B]);

      final ownerBook = xl.Excel.decodeBytes(ownerFile.bytes);
      expect(ownerBook.tables.keys, containsAll(['Posisi Stok', 'Ringkasan']));

      final stockSheet = ownerBook.tables['Posisi Stok']!;
      expect(stockSheet.maxRows, 3); // 1 header + 2 produk
      // Formula injection pada nama produk ternetralkan dengan tanda kutip tunggal
      final sanitizedName = stockSheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 1)).value;
      expect(sanitizedName.toString(), '\'=CMD("evil")');
      // Stok dan harga tersimpan sebagai angka bulat asli agar bisa langsung di-SUM di Excel
      final stockVal = stockSheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: 1)).value;
      expect(stockVal, isA<xl.IntCellValue>());
      expect((stockVal! as xl.IntCellValue).value, 5);

      final ownerSummaryDump = _sheetTextDump(ownerBook.tables['Ringkasan']!);
      expect(ownerSummaryDump, contains('Total Nilai Modal Aset'));
      expect(ownerSummaryDump, contains('Toko Maju Jaya'));

      // 2. Mode STAFF (includeCostPrice = false) -> zero kolom & angka modal di seluruh sheet
      final staffFile = await buildStockReportFile(
        products,
        format: ReportExportFormat.excel,
        generatedAt: now,
        businessName: 'Toko Maju Jaya',
        includeCostPrice: false,
      );
      final staffBook = xl.Excel.decodeBytes(staffFile.bytes);
      final staffStockDump = _sheetTextDump(staffBook.tables['Posisi Stok']!);
      final staffSummaryDump = _sheetTextDump(staffBook.tables['Ringkasan']!);
      expect(staffStockDump, isNot(contains('Harga Modal')));
      expect(staffStockDump, isNot(contains('98765')));
      expect(staffSummaryDump, isNot(contains('Total Nilai Modal Aset')));
      expect(staffSummaryDump, isNot(contains('Estimasi Margin')));
    });

    test('PDF (.pdf) valid untuk data berisi karakter khusus/emoji, data kosong, dan multi-halaman', () async {
      final trickyProducts = [
        _sampleProduct(name: 'Kopi Arabika ☕ — Spesial • 250ml', category: 'Minuman & Kafe'),
        for (var i = 0; i < 35; i++) _sampleProduct(id: 'p-$i', name: 'Produk Uji #$i', barcode: '899000$i'),
      ];

      final pdfFile = await buildStockReportFile(
        trickyProducts,
        format: ReportExportFormat.pdf,
        generatedAt: now,
        businessName: 'Toko Maju Jaya — Pusat',
        businessCode: 'TMJ01',
        includeCostPrice: true,
      );
      expect(pdfFile.filename, endsWith('.pdf'));
      expect(pdfFile.mimeType, 'application/pdf');
      expect(ascii.decode(pdfFile.bytes.take(5).toList()), '%PDF-');
      expect(pdfFile.bytes.length, greaterThan(1500));

      final emptyPdf = await buildStockReportFile(
        const [],
        format: ReportExportFormat.pdf,
        generatedAt: now,
        includeCostPrice: false,
      );
      expect(ascii.decode(emptyPdf.bytes.take(5).toList()), '%PDF-');
    });
  });

  group('Laporan Riwayat Transaksi (CSV, Excel .xlsx, PDF)', () {
    test('Excel (.xlsx) valid dengan sheet Riwayat Transaksi + Ringkasan, sanitasi catatan, & RBAC', () async {
      final txs = [
        _sampleTx(id: 'tx-1', notes: '=HYPERLINK("http://evil")', unitCost: 77777),
        _sampleTx(id: 'tx-2', number: 'TMJ01-2026-000002', type: TransactionType.stockOut, qty: 2, unitCost: 77777),
      ];

      final ownerFile = await buildTransactionReportFile(
        txs,
        format: ReportExportFormat.excel,
        generatedAt: now,
        businessName: 'Toko Maju Jaya',
        businessCode: 'TMJ01',
        periodLabel: '30 Hari',
        includeCostPrice: true,
      );
      expect(ownerFile.filename, endsWith('.xlsx'));
      expect(ownerFile.bytes.take(2).toList(), [0x50, 0x4B]);

      final book = xl.Excel.decodeBytes(ownerFile.bytes);
      expect(book.tables.keys, containsAll(['Riwayat Transaksi', 'Ringkasan']));
      final txSheet = book.tables['Riwayat Transaksi']!;
      expect(txSheet.maxRows, 3); // header + 2 baris item
      final noteCell = txSheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: 1)).value;
      expect(noteCell.toString(), '\'=HYPERLINK("http://evil")');

      final staffFile = await buildTransactionReportFile(
        txs,
        format: ReportExportFormat.excel,
        generatedAt: now,
        includeCostPrice: false,
      );
      final staffDump = _sheetTextDump(xl.Excel.decodeBytes(staffFile.bytes).tables['Riwayat Transaksi']!);
      expect(staffDump, isNot(contains('Harga Modal Snapshot')));
      expect(staffDump, isNot(contains('77777')));
    });

    test('PDF (.pdf) transaksi valid untuk data penuh, banyak halaman, dan daftar kosong', () async {
      final txs = [
        for (var i = 0; i < 40; i++)
          _sampleTx(
            id: 'tx-$i',
            number: 'TMJ01-2026-${(i + 1).toString().padLeft(6, '0')}',
            type: i.isEven ? TransactionType.stockIn : TransactionType.stockOut,
            notes: 'Catatan #$i — OK ✓',
          ),
      ];

      final pdfFile = await buildTransactionReportFile(
        txs,
        format: ReportExportFormat.pdf,
        generatedAt: now,
        businessName: 'Toko Maju Jaya',
        businessCode: 'TMJ01',
        periodLabel: '7 Hari',
        includeCostPrice: true,
      );
      expect(pdfFile.filename, endsWith('.pdf'));
      expect(pdfFile.mimeType, 'application/pdf');
      expect(ascii.decode(pdfFile.bytes.take(5).toList()), '%PDF-');
      expect(pdfFile.bytes.length, greaterThan(1500));

      final emptyPdf = await buildTransactionReportFile(
        const [],
        format: ReportExportFormat.pdf,
        generatedAt: now,
        periodLabel: 'Hari Ini',
        includeCostPrice: false,
      );
      expect(ascii.decode(emptyPdf.bytes.take(5).toList()), '%PDF-');
    });
  });
}
