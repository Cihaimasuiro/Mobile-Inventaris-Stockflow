import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:stokflow/core/utils/date_formatter.dart';
import 'package:stokflow/core/utils/rupiah_formatter.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

/// Generator cetak struk thermal (PDF 58mm/80mm + raw byte ESC/POS Bluetooth)
/// dan label barcode produk (EAN-13 / Code128 PDF 50x30mm) — 100% pure Dart tanpa native SDK rapuh.
abstract final class ThermalPrintGenerator {
  static String _asciiSafe(String raw) => raw.replaceAll(RegExp(r'[^\x20-\x7E]'), ' ').trim();

  static bool _isValidEan13(String raw) {
    if (!RegExp(r'^\d{13}$').hasMatch(raw)) return false;
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = raw.codeUnitAt(i) - 48;
      sum += i.isEven ? d : d * 3;
    }
    final check = (10 - (sum % 10)) % 10;
    return check == (raw.codeUnitAt(12) - 48);
  }

  /// Membangun dokumen PDF struk thermal (58mm atau 80mm) siap cetak / bagikan ke printer thermal.
  static Future<Uint8List> buildThermalReceiptPdf({
    required StockTransaction transaction,
    required AuthSession session,
    int paperWidthMm = 58,
  }) async {
    final widthMm = paperWidthMm >= 80 ? 80.0 : 58.0;
    final pageFormat = PdfPageFormat(widthMm * PdfPageFormat.mm, double.infinity, marginAll: 3.5 * PdfPageFormat.mm);
    final isIn = transaction.type == TransactionType.stockIn;
    final showCost = session.canViewCostPrice;
    final totalCost = transaction.items.fold<int>(0, (sum, i) => sum + i.quantity * i.unitCostSnapshot);
    final doc = pw.Document(title: 'Struk ${transaction.number}', author: session.businessName);

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              _asciiSafe(session.businessName),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              'Kode: ${_asciiSafe(session.businessCode)}',
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 7.5),
            ),
            if (session.address != null && session.address!.trim().isNotEmpty)
              pw.Text(
                _asciiSafe(session.address!),
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 7),
              ),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 0.6),
            pw.SizedBox(height: 3),
            pw.Text(
              isIn ? 'BUKTI BARANG MASUK' : 'BUKTI BARANG KELUAR',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 3),
            _metaRow('No', transaction.number),
            _metaRow('Waktu', formatFullDateTime(transaction.transactionAt)),
            _metaRow('Petugas', _asciiSafe(session.userName)),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 0.6),
            pw.SizedBox(height: 3),
            for (final item in transaction.items) ...[
              pw.Text(_asciiSafe(item.productName), style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    '${isIn ? '+' : '-'}${item.quantity} ${_asciiSafe(item.unit)}',
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                  if (showCost)
                    pw.Text('@ ${formatRupiah(item.unitCostSnapshot)}', style: const pw.TextStyle(fontSize: 7.5)),
                ],
              ),
              pw.SizedBox(height: 2.5),
            ],
            pw.Divider(thickness: 0.6),
            pw.SizedBox(height: 3),
            _metaRow('Total Item', '${transaction.items.length} SKU'),
            _metaRow('Total Unit', '${isIn ? '+' : '-'}${transaction.totalQuantity} unit', bold: true),
            if (showCost) _metaRow('Nilai Modal', formatRupiah(totalCost), bold: true),
            if (transaction.notes != null && transaction.notes!.trim().isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text('Catatan: ${_asciiSafe(transaction.notes!)}', style: const pw.TextStyle(fontSize: 7)),
            ],
            pw.SizedBox(height: 6),
            pw.Text('StokFlow Inventaris UMKM', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 7)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _metaRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(fontSize: 7.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: style),
        pw.SizedBox(width: 6),
        pw.Flexible(
          child: pw.Text(value, textAlign: pw.TextAlign.right, style: style),
        ),
      ],
    );
  }

  /// Menghasilkan payload raw byte ESC/POS standar untuk printer thermal Bluetooth 58mm (32 char) / 80mm (48 char).
  static Uint8List buildEscPosReceiptBytes({
    required StockTransaction transaction,
    required AuthSession session,
    int charsPerLine = 32,
  }) {
    final width = charsPerLine.clamp(24, 48);
    final sep = '-' * width;
    final isIn = transaction.type == TransactionType.stockIn;
    final showCost = session.canViewCostPrice;
    final totalCost = transaction.items.fold<int>(0, (sum, i) => sum + i.quantity * i.unitCostSnapshot);
    final out = BytesBuilder(copy: false);

    void cmd(List<int> bytes) => out.add(bytes);
    void line(String text) => out.add(ascii.encode('${_asciiSafe(text)}\n'));
    void kv(String left, String right) {
      final l = _asciiSafe(left);
      final r = _asciiSafe(right);
      final spaces = (width - l.length - r.length).clamp(1, width);
      line('$l${' ' * spaces}$r');
    }

    // ESC @ (initialize printer)
    cmd([0x1B, 0x40]);
    // Center + Bold ON
    cmd([0x1B, 0x61, 0x01, 0x1B, 0x45, 0x01]);
    line(session.businessName);
    cmd([0x1B, 0x45, 0x00]);
    line('Kode: ${session.businessCode}');
    if (session.address != null && session.address!.trim().isNotEmpty) {
      line(session.address!);
    }
    line(sep);
    cmd([0x1B, 0x45, 0x01]);
    line(isIn ? 'BUKTI BARANG MASUK' : 'BUKTI BARANG KELUAR');
    cmd([0x1B, 0x45, 0x00, 0x1B, 0x61, 0x00]); // Left align
    kv('No', transaction.number);
    kv('Tgl', formatFullDateTime(transaction.transactionAt));
    kv('User', session.userName);
    line(sep);
    for (final item in transaction.items) {
      line(item.productName);
      final qtyStr = '${isIn ? '+' : '-'}${item.quantity} ${item.unit}';
      if (showCost) {
        kv('  $qtyStr', '@${formatRupiah(item.unitCostSnapshot)}');
      } else {
        line('  $qtyStr');
      }
    }
    line(sep);
    kv('Total SKU', '${transaction.items.length}');
    kv('Total Unit', '${isIn ? '+' : '-'}${transaction.totalQuantity}');
    if (showCost) {
      kv('Nilai Modal', formatRupiah(totalCost));
    }
    if (transaction.notes != null && transaction.notes!.trim().isNotEmpty) {
      line('Cat: ${transaction.notes!}');
    }
    line(sep);
    cmd([0x1B, 0x61, 0x01]);
    line('StokFlow Inventaris UMKM');
    // Feed 3 lines & partial cut (GS V 66 0)
    cmd([0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]);
    return out.toBytes();
  }

  /// Menghasilkan PDF stiker label barcode thermal (50x30mm per halaman) untuk produk dengan SKU/barcode.
  /// Menggunakan EAN-13 jika kode 13 digit valid, atau Code128 untuk kode alfanumerik lainnya.
  /// Tidak pernah mencetak `costPrice` pada label rak.
  static Future<Uint8List> buildBarcodeLabelPdf({
    required Product product,
    required AuthSession session,
    int copies = 1,
  }) async {
    final code = product.skuBarcode?.trim() ?? '';
    if (code.isEmpty) {
      throw ArgumentError('Produk belum memiliki kode SKU/Barcode.');
    }
    final count = copies.clamp(1, 50);
    final barcodeType = _isValidEan13(code) ? pw.Barcode.ean13() : pw.Barcode.code128();
    const format = PdfPageFormat(50 * PdfPageFormat.mm, 30 * PdfPageFormat.mm, marginAll: 2.2 * PdfPageFormat.mm);
    final doc = pw.Document(title: 'Label ${_asciiSafe(product.name)}', author: session.businessName);

    for (var i = 0; i < count; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: format,
          build: (_) => pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      _asciiSafe(product.name),
                      maxLines: 1,
                      style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  pw.SizedBox(width: 4),
                  pw.Text(
                    formatRupiah(product.sellingPrice),
                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                  ),
                ],
              ),
              pw.SizedBox(height: 1.5),
              pw.Expanded(
                child: pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: barcodeType,
                    data: code,
                    drawText: true,
                    textStyle: const pw.TextStyle(fontSize: 6.5),
                    width: 43 * PdfPageFormat.mm,
                    height: 14 * PdfPageFormat.mm,
                  ),
                ),
              ),
              pw.Text(
                '${_asciiSafe(session.businessName)} (${_asciiSafe(product.unit)})',
                textAlign: pw.TextAlign.center,
                maxLines: 1,
                style: const pw.TextStyle(fontSize: 5.5),
              ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }
}
