import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:stokflow/core/utils/csv_exporter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/inventory_summary.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

/// Format ekspor laporan yang didukung StokFlow (CSV, Excel `.xlsx`, dan PDF).
enum ReportExportFormat {
  csv(extension: 'csv', mimeType: 'text/csv', label: 'CSV (UTF-8)', shortLabel: 'CSV'),
  excel(
    extension: 'xlsx',
    mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    label: 'Excel (.xlsx)',
    shortLabel: 'Excel',
  ),
  pdf(extension: 'pdf', mimeType: 'application/pdf', label: 'PDF', shortLabel: 'PDF');

  const ReportExportFormat({
    required this.extension,
    required this.mimeType,
    required this.label,
    required this.shortLabel,
  });

  final String extension;
  final String mimeType;
  final String label;
  final String shortLabel;
}

/// Hasil berkas laporan siap dibagikan lewat native share sheet (`share_plus`).
class ExportedReportFile {
  const ExportedReportFile({required this.filename, required this.mimeType, required this.bytes, required this.format});

  final String filename;
  final String mimeType;
  final Uint8List bytes;
  final ReportExportFormat format;
}

/// Nama berkas laporan aman dengan stempel tanggal lokal dan ekstensi sesuai [format].
String buildReportFilename(String prefix, DateTime now, ReportExportFormat format) {
  final local = now.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${local.year}${two(local.month)}${two(local.day)}-${two(local.hour)}${two(local.minute)}';
  return 'stokflow-$prefix-$stamp.${format.extension}';
}

/// Mitigasi spreadsheet formula injection (OWASP CWE-1236) untuk sel teks di Excel `.xlsx`.
String sanitizeSpreadsheetText(Object? value) {
  final text = (value ?? '').toString();
  if (text.isEmpty) return text;
  final first = text[0];
  if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t' || first == '\r') {
    return "'$text";
  }
  return text;
}

String _formatLocalTimestamp(DateTime utc) {
  final local = utc.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

/// Menjamin teks aman dirender font standar PDF Helvetica (WinAnsi Latin-1) tanpa crash glyph hilang.
String _pdfSafe(Object? value) {
  final raw = (value ?? '').toString();
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    if (rune == 0x2013 || rune == 0x2014) {
      buffer.write('-');
    } else if (rune == 0x00B7) {
      buffer.write(' | ');
    } else if (rune == 0x09 || rune == 0x0A || (rune >= 0x20 && rune <= 0x7E) || (rune >= 0xA0 && rune <= 0xFF)) {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// Menghasilkan berkas laporan posisi stok pada [format] (`CSV`, `Excel .xlsx`, atau `PDF`).
Future<ExportedReportFile> buildStockReportFile(
  List<Product> products, {
  required ReportExportFormat format,
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  bool includeCostPrice = true,
}) async {
  final filename = buildReportFilename('stok', generatedAt, format);
  final Uint8List bytes = switch (format) {
    ReportExportFormat.csv => Uint8List.fromList(
      utf8.encode(buildStockCsv(products, includeCostPrice: includeCostPrice)),
    ),
    ReportExportFormat.excel => buildStockExcelBytes(
      products,
      generatedAt: generatedAt,
      businessName: businessName,
      businessCode: businessCode,
      includeCostPrice: includeCostPrice,
    ),
    ReportExportFormat.pdf => await buildStockPdfBytes(
      products,
      generatedAt: generatedAt,
      businessName: businessName,
      businessCode: businessCode,
      includeCostPrice: includeCostPrice,
    ),
  };
  return ExportedReportFile(filename: filename, mimeType: format.mimeType, bytes: bytes, format: format);
}

/// Menghasilkan berkas laporan riwayat transaksi pada [format] (`CSV`, `Excel .xlsx`, atau `PDF`).
Future<ExportedReportFile> buildTransactionReportFile(
  List<StockTransaction> transactions, {
  required ReportExportFormat format,
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  String periodLabel = 'Semua',
  bool includeCostPrice = true,
}) async {
  final filename = buildReportFilename('transaksi', generatedAt, format);
  final Uint8List bytes = switch (format) {
    ReportExportFormat.csv => Uint8List.fromList(
      utf8.encode(buildTransactionCsv(transactions, includeCostPrice: includeCostPrice)),
    ),
    ReportExportFormat.excel => buildTransactionExcelBytes(
      transactions,
      generatedAt: generatedAt,
      businessName: businessName,
      businessCode: businessCode,
      periodLabel: periodLabel,
      includeCostPrice: includeCostPrice,
    ),
    ReportExportFormat.pdf => await buildTransactionPdfBytes(
      transactions,
      generatedAt: generatedAt,
      businessName: businessName,
      businessCode: businessCode,
      periodLabel: periodLabel,
      includeCostPrice: includeCostPrice,
    ),
  };
  return ExportedReportFile(filename: filename, mimeType: format.mimeType, bytes: bytes, format: format);
}

// ============================================================================
// EXCEL (.xlsx) BUILDERS
// ============================================================================

final xl.CellStyle _xlHeaderStyle = xl.CellStyle(
  bold: true,
  fontColorHex: xl.ExcelColor.fromHexString('FF00680D'),
  backgroundColorHex: xl.ExcelColor.fromHexString('FFE6F5EA'),
);

final xl.CellStyle _xlBoldStyle = xl.CellStyle(bold: true);

void _styleRow(xl.Sheet sheet, int rowIndex, int columnCount, xl.CellStyle style) {
  for (var c = 0; c < columnCount; c++) {
    sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowIndex)).cellStyle = style;
  }
}

xl.TextCellValue _xlText(Object? value) => xl.TextCellValue(sanitizeSpreadsheetText(value));

/// Menghasilkan workbook Excel (`.xlsx`) laporan posisi stok (sheet `Posisi Stok` + `Ringkasan`).
Uint8List buildStockExcelBytes(
  List<Product> products, {
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  bool includeCostPrice = true,
}) {
  final workbook = xl.Excel.createExcel();
  final defaultSheet = workbook.getDefaultSheet() ?? 'Sheet1';
  workbook.rename(defaultSheet, 'Posisi Stok');
  final sheet = workbook['Posisi Stok'];

  final headers = <String>[
    'SKU/Barcode',
    'Nama Produk',
    'Kategori',
    'Satuan',
    'Stok Saat Ini',
    if (includeCostPrice) 'Harga Modal',
    'Harga Jual',
    if (includeCostPrice) 'Nilai Modal Aset',
    'Potensi Nilai Jual',
    'Status',
    'Status Sinkron',
  ];
  sheet.appendRow([for (final h in headers) xl.TextCellValue(h)]);
  _styleRow(sheet, 0, headers.length, _xlHeaderStyle);

  for (final p in products) {
    sheet.appendRow([
      _xlText(p.skuBarcode ?? ''),
      _xlText(p.name),
      _xlText(p.category ?? ''),
      _xlText(p.unit),
      xl.IntCellValue(p.currentStock),
      if (includeCostPrice) xl.IntCellValue(p.costPrice),
      xl.IntCellValue(p.sellingPrice),
      if (includeCostPrice) xl.IntCellValue(p.currentStock * p.costPrice),
      xl.IntCellValue(p.currentStock * p.sellingPrice),
      _xlText(p.status.wire),
      _xlText(p.syncStatus.wire),
    ]);
  }

  final summary = InventorySummary.fromProducts(products);
  final summarySheet = workbook['Ringkasan'];
  summarySheet.appendRow([xl.TextCellValue('Metrik'), xl.TextCellValue('Nilai')]);
  _styleRow(summarySheet, 0, 2, _xlHeaderStyle);

  final summaryRows = <List<xl.CellValue>>[
    if (businessName.trim().isNotEmpty) [xl.TextCellValue('Nama Toko'), _xlText(businessName)],
    if (businessCode.trim().isNotEmpty) [xl.TextCellValue('Kode Toko'), _xlText(businessCode)],
    [xl.TextCellValue('Waktu Cetak'), xl.TextCellValue(_formatLocalTimestamp(generatedAt))],
    [xl.TextCellValue('SKU Aktif'), xl.IntCellValue(summary.activeSkuCount)],
    [xl.TextCellValue('Total Unit Stok'), xl.IntCellValue(summary.totalUnits)],
    [xl.TextCellValue('Produk Tersedia'), xl.IntCellValue(summary.inStockSkuCount)],
    [xl.TextCellValue('Produk Stok Menipis'), xl.IntCellValue(summary.lowStockSkuCount)],
    [xl.TextCellValue('Produk Habis'), xl.IntCellValue(summary.outOfStockSkuCount)],
    if (includeCostPrice) [xl.TextCellValue('Total Nilai Modal Aset'), xl.IntCellValue(summary.totalCostValue)],
    [xl.TextCellValue('Potensi Nilai Jual'), xl.IntCellValue(summary.totalSellingValue)],
    if (includeCostPrice) [xl.TextCellValue('Estimasi Margin'), xl.IntCellValue(summary.potentialMargin)],
  ];
  for (final row in summaryRows) {
    summarySheet.appendRow(row);
  }
  if (includeCostPrice && summaryRows.length >= 3) {
    _styleRow(summarySheet, summaryRows.length - 2, 2, _xlBoldStyle);
  }

  final encoded = workbook.encode();
  if (encoded == null) {
    throw StateError('Gagal membentuk berkas Excel posisi stok.');
  }
  return Uint8List.fromList(encoded);
}

/// Menghasilkan workbook Excel (`.xlsx`) laporan riwayat mutasi stok (per item transaksi).
Uint8List buildTransactionExcelBytes(
  List<StockTransaction> transactions, {
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  String periodLabel = 'Semua',
  bool includeCostPrice = true,
}) {
  final workbook = xl.Excel.createExcel();
  final defaultSheet = workbook.getDefaultSheet() ?? 'Sheet1';
  workbook.rename(defaultSheet, 'Riwayat Transaksi');
  final sheet = workbook['Riwayat Transaksi'];

  final headers = <String>[
    'Nomor Transaksi',
    'Waktu Transaksi',
    'Jenis',
    'Nama Produk',
    'Satuan',
    'Jumlah',
    if (includeCostPrice) 'Harga Modal Snapshot',
    if (includeCostPrice) 'Total Nilai Modal',
    'Catatan',
    'Status Sinkron',
  ];
  sheet.appendRow([for (final h in headers) xl.TextCellValue(h)]);
  _styleRow(sheet, 0, headers.length, _xlHeaderStyle);

  var stockInCount = 0;
  var stockOutCount = 0;
  var totalUnitsIn = 0;
  var totalUnitsOut = 0;

  for (final tx in transactions) {
    if (tx.type == TransactionType.stockIn) {
      stockInCount++;
    } else {
      stockOutCount++;
    }
    for (final item in tx.items) {
      if (tx.type == TransactionType.stockIn) {
        totalUnitsIn += item.quantity;
      } else {
        totalUnitsOut += item.quantity;
      }
      sheet.appendRow([
        _xlText(tx.number),
        xl.TextCellValue(_formatLocalTimestamp(tx.transactionAt)),
        _xlText(tx.type.wire),
        _xlText(item.productName),
        _xlText(item.unit),
        xl.IntCellValue(item.quantity),
        if (includeCostPrice) xl.IntCellValue(item.unitCostSnapshot),
        if (includeCostPrice) xl.IntCellValue(item.quantity * item.unitCostSnapshot),
        _xlText(tx.notes ?? ''),
        _xlText(tx.syncStatus.wire),
      ]);
    }
  }

  final summarySheet = workbook['Ringkasan'];
  summarySheet.appendRow([xl.TextCellValue('Metrik'), xl.TextCellValue('Nilai')]);
  _styleRow(summarySheet, 0, 2, _xlHeaderStyle);
  for (final row in <List<xl.CellValue>>[
    if (businessName.trim().isNotEmpty) [xl.TextCellValue('Nama Toko'), _xlText(businessName)],
    if (businessCode.trim().isNotEmpty) [xl.TextCellValue('Kode Toko'), _xlText(businessCode)],
    [xl.TextCellValue('Periode / Filter'), _xlText(periodLabel)],
    [xl.TextCellValue('Waktu Cetak'), xl.TextCellValue(_formatLocalTimestamp(generatedAt))],
    [xl.TextCellValue('Total Transaksi'), xl.IntCellValue(transactions.length)],
    [xl.TextCellValue('Transaksi Masuk (STOCK_IN)'), xl.IntCellValue(stockInCount)],
    [xl.TextCellValue('Total Unit Masuk'), xl.IntCellValue(totalUnitsIn)],
    [xl.TextCellValue('Transaksi Keluar (STOCK_OUT)'), xl.IntCellValue(stockOutCount)],
    [xl.TextCellValue('Total Unit Keluar'), xl.IntCellValue(totalUnitsOut)],
  ]) {
    summarySheet.appendRow(row);
  }

  final encoded = workbook.encode();
  if (encoded == null) {
    throw StateError('Gagal membentuk berkas Excel riwayat transaksi.');
  }
  return Uint8List.fromList(encoded);
}

// ============================================================================
// PDF (.pdf) BUILDERS
// ============================================================================

const PdfColor _pdfGreen = PdfColor.fromInt(0xFF00880F);
const PdfColor _pdfGreenDark = PdfColor.fromInt(0xFF00680D);
const PdfColor _pdfGreenTint = PdfColor.fromInt(0xFFE6F5EA);
const PdfColor _pdfInk = PdfColor.fromInt(0xFF111315);
const PdfColor _pdfMuted = PdfColor.fromInt(0xFF5F666D);
const PdfColor _pdfBorder = PdfColor.fromInt(0xFFDCE1E5);
const PdfColor _pdfAltRow = PdfColor.fromInt(0xFFF7F9FA);

pw.Widget _buildPdfHeader({
  required String title,
  required String businessName,
  required String businessCode,
  required DateTime generatedAt,
  String? subtitle,
}) {
  final storeLine = [
    if (businessName.trim().isNotEmpty) _pdfSafe(businessName),
    if (businessCode.trim().isNotEmpty) 'Kode ${_pdfSafe(businessCode)}',
  ].join(' - ');

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'STOKFLOW UMKM',
                style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _pdfGreen),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                _pdfSafe(title),
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _pdfInk),
              ),
              if (storeLine.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(storeLine, style: const pw.TextStyle(fontSize: 9.5, color: _pdfMuted)),
              ],
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Dicetak: ${_formatLocalTimestamp(generatedAt)}',
                style: const pw.TextStyle(fontSize: 8.5, color: _pdfMuted),
              ),
              if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  _pdfSafe(subtitle),
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _pdfInk),
                ),
              ],
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 6),
      pw.Divider(color: _pdfGreen, thickness: 1.2, height: 1),
      pw.SizedBox(height: 10),
    ],
  );
}

pw.Widget _buildPdfKpiBox(String label, String value, {PdfColor valueColor = _pdfInk}) => pw.Expanded(
  child: pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _pdfBorder, width: 0.7),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(_pdfSafe(label), style: const pw.TextStyle(fontSize: 7.5, color: _pdfMuted)),
        pw.SizedBox(height: 2),
        pw.Text(
          _pdfSafe(value),
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: valueColor),
        ),
      ],
    ),
  ),
);

/// Menghasilkan dokumen PDF (A4 Landscape, multi-halaman) laporan posisi stok.
Future<Uint8List> buildStockPdfBytes(
  List<Product> products, {
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  bool includeCostPrice = true,
}) async {
  final doc = pw.Document(title: 'Laporan Posisi Stok', author: 'StokFlow UMKM');
  final summary = InventorySummary.fromProducts(products);

  final headers = <String>[
    'SKU/Barcode',
    'Nama Produk',
    'Kategori',
    'Stok',
    if (includeCostPrice) 'Harga Modal',
    'Harga Jual',
    if (includeCostPrice) 'Nilai Modal',
    'Potensi Jual',
    'Status',
  ];

  final data = <List<String>>[
    for (final p in products)
      [
        _pdfSafe(p.skuBarcode ?? '-'),
        _pdfSafe(p.name),
        _pdfSafe(p.category ?? '-'),
        '${p.currentStock} ${_pdfSafe(p.unit)}',
        if (includeCostPrice) formatRupiah(p.costPrice),
        formatRupiah(p.sellingPrice),
        if (includeCostPrice) formatRupiah(p.currentStock * p.costPrice),
        formatRupiah(p.currentStock * p.sellingPrice),
        p.status == ProductStatus.archived ? 'Arsip' : 'Aktif',
      ],
  ];

  final rightAlignedCols = includeCostPrice
      ? const {
          3: pw.Alignment.centerRight,
          4: pw.Alignment.centerRight,
          5: pw.Alignment.centerRight,
          6: pw.Alignment.centerRight,
          7: pw.Alignment.centerRight,
        }
      : const {3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight, 5: pw.Alignment.centerRight};

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      header: (_) => _buildPdfHeader(
        title: 'Laporan Posisi Stok',
        businessName: businessName,
        businessCode: businessCode,
        generatedAt: generatedAt,
        subtitle: '${products.length} produk terdaftar',
      ),
      footer: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('StokFlow - Mobile Inventaris UMKM', style: const pw.TextStyle(fontSize: 7.5, color: _pdfMuted)),
            pw.Text(
              'Halaman ${context.pageNumber} / ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 7.5, color: _pdfMuted),
            ),
          ],
        ),
      ),
      build: (_) => [
        pw.Row(
          children: [
            _buildPdfKpiBox('SKU Aktif / Total Unit', '${summary.activeSkuCount} SKU / ${summary.totalUnits} unit'),
            pw.SizedBox(width: 8),
            _buildPdfKpiBox(
              'Tersedia / Habis',
              '${summary.inStockSkuCount} tersedia / ${summary.outOfStockSkuCount} habis',
            ),
            if (includeCostPrice) ...[
              pw.SizedBox(width: 8),
              _buildPdfKpiBox(
                'Total Nilai Modal Aset',
                formatRupiah(summary.totalCostValue),
                valueColor: _pdfGreenDark,
              ),
            ],
            pw.SizedBox(width: 8),
            _buildPdfKpiBox('Potensi Nilai Jual', formatRupiah(summary.totalSellingValue)),
          ],
        ),
        pw.SizedBox(height: 12),
        if (data.isEmpty)
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _pdfBorder)),
            child: pw.Text('Belum ada produk terdaftar.', style: const pw.TextStyle(fontSize: 9.5, color: _pdfMuted)),
          )
        else
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: data,
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _pdfGreenDark),
            headerDecoration: const pw.BoxDecoration(color: _pdfGreenTint),
            cellStyle: const pw.TextStyle(fontSize: 8, color: _pdfInk),
            oddRowDecoration: const pw.BoxDecoration(color: _pdfAltRow),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            headerPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            border: pw.TableBorder.all(color: _pdfBorder, width: 0.5),
            cellAlignments: rightAlignedCols,
            headerAlignments: rightAlignedCols,
          ),
      ],
    ),
  );

  return doc.save();
}

/// Menghasilkan dokumen PDF (A4 Landscape, multi-halaman) laporan riwayat transaksi.
Future<Uint8List> buildTransactionPdfBytes(
  List<StockTransaction> transactions, {
  required DateTime generatedAt,
  String businessName = '',
  String businessCode = '',
  String periodLabel = 'Semua',
  bool includeCostPrice = true,
}) async {
  final doc = pw.Document(title: 'Laporan Riwayat Transaksi', author: 'StokFlow UMKM');

  var stockInCount = 0;
  var stockOutCount = 0;
  final data = <List<String>>[];

  for (final tx in transactions) {
    final isIn = tx.type == TransactionType.stockIn;
    if (isIn) {
      stockInCount++;
    } else {
      stockOutCount++;
    }
    for (final item in tx.items) {
      data.add([
        _pdfSafe(tx.number),
        _formatLocalTimestamp(tx.transactionAt),
        isIn ? 'Masuk' : 'Keluar',
        _pdfSafe(item.productName),
        '${item.quantity} ${_pdfSafe(item.unit)}',
        if (includeCostPrice) formatRupiah(item.unitCostSnapshot),
        if (includeCostPrice) formatRupiah(item.quantity * item.unitCostSnapshot),
        _pdfSafe(tx.notes ?? '-'),
      ]);
    }
  }

  final headers = <String>[
    'No. Transaksi',
    'Waktu',
    'Jenis',
    'Nama Produk',
    'Jumlah',
    if (includeCostPrice) 'Modal Snapshot',
    if (includeCostPrice) 'Total Modal',
    'Catatan',
  ];

  final rightAlignedCols = includeCostPrice
      ? const {4: pw.Alignment.centerRight, 5: pw.Alignment.centerRight, 6: pw.Alignment.centerRight}
      : const {4: pw.Alignment.centerRight};

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      header: (_) => _buildPdfHeader(
        title: 'Laporan Riwayat Transaksi',
        businessName: businessName,
        businessCode: businessCode,
        generatedAt: generatedAt,
        subtitle: 'Periode: $periodLabel',
      ),
      footer: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('StokFlow - Mobile Inventaris UMKM', style: const pw.TextStyle(fontSize: 7.5, color: _pdfMuted)),
            pw.Text(
              'Halaman ${context.pageNumber} / ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 7.5, color: _pdfMuted),
            ),
          ],
        ),
      ),
      build: (_) => [
        pw.Row(
          children: [
            _buildPdfKpiBox('Total Transaksi', '${transactions.length} transaksi'),
            pw.SizedBox(width: 8),
            _buildPdfKpiBox('Barang Masuk', '$stockInCount transaksi', valueColor: _pdfGreenDark),
            pw.SizedBox(width: 8),
            _buildPdfKpiBox('Barang Keluar', '$stockOutCount transaksi'),
            pw.SizedBox(width: 8),
            _buildPdfKpiBox('Total Baris Item', '${data.length} baris'),
          ],
        ),
        pw.SizedBox(height: 12),
        if (data.isEmpty)
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _pdfBorder)),
            child: pw.Text(
              'Tidak ada transaksi pada periode ini.',
              style: const pw.TextStyle(fontSize: 9.5, color: _pdfMuted),
            ),
          )
        else
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: data,
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _pdfGreenDark),
            headerDecoration: const pw.BoxDecoration(color: _pdfGreenTint),
            cellStyle: const pw.TextStyle(fontSize: 8, color: _pdfInk),
            oddRowDecoration: const pw.BoxDecoration(color: _pdfAltRow),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            headerPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            border: pw.TableBorder.all(color: _pdfBorder, width: 0.5),
            cellAlignments: rightAlignedCols,
            headerAlignments: rightAlignedCols,
          ),
      ],
    ),
  );

  return doc.save();
}
