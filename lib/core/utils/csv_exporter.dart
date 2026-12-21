import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

/// Escape satu sel CSV mengikuti RFC 4180 sekaligus proteksi CSV Formula Injection (OWASP CWE-1236)
/// agar file CSV aman saat dibuka di Microsoft Excel atau Google Sheets.
String escapeCsvCell(Object? value) {
  var text = (value ?? '').toString();
  // Cegah formula injection pada sel yang diawali karakter eksekusi spreadsheet.
  if (text.isNotEmpty) {
    final first = text[0];
    if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t' || first == '\r') {
      text = "'$text";
    }
  }
  final needsQuotes = text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r');
  if (!needsQuotes) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _encodeCsvRows(List<List<Object?>> rows, {bool includeBom = true}) {
  final buffer = StringBuffer();
  if (includeBom) buffer.write('\uFEFF');
  for (var i = 0; i < rows.length; i++) {
    if (i > 0) buffer.write('\r\n');
    final row = rows[i];
    for (var j = 0; j < row.length; j++) {
      if (j > 0) buffer.write(',');
      buffer.write(escapeCsvCell(row[j]));
    }
  }
  return buffer.toString();
}

String _isoLocalTimestamp(DateTime utc) {
  final local = utc.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

/// Menghasilkan laporan posisi stok dalam format CSV (UTF-8 BOM, siap buka di Excel).
/// Jika [includeCostPrice] false (mis. peran STAFF), kolom harga modal & nilai modal tidak disertakan.
String buildStockCsv(List<Product> products, {bool includeCostPrice = true, bool includeBom = true}) {
  final rows = <List<Object?>>[
    [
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
    ],
  ];

  for (final p in products) {
    rows.add([
      p.skuBarcode ?? '',
      p.name,
      p.category ?? '',
      p.unit,
      p.currentStock,
      if (includeCostPrice) p.costPrice,
      p.sellingPrice,
      if (includeCostPrice) p.currentStock * p.costPrice,
      p.currentStock * p.sellingPrice,
      p.status.wire,
      p.syncStatus.wire,
    ]);
  }

  return _encodeCsvRows(rows, includeBom: includeBom);
}

/// Menghasilkan laporan riwayat mutasi stok (per item transaksi) dalam format CSV.
/// Jika [includeCostPrice] false, kolom harga modal snapshot tidak disertakan.
String buildTransactionCsv(
  List<StockTransaction> transactions, {
  bool includeCostPrice = true,
  bool includeBom = true,
}) {
  final rows = <List<Object?>>[
    [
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
    ],
  ];

  for (final tx in transactions) {
    for (final item in tx.items) {
      rows.add([
        tx.number,
        _isoLocalTimestamp(tx.transactionAt),
        tx.type.wire,
        item.productName,
        item.unit,
        item.quantity,
        if (includeCostPrice) item.unitCostSnapshot,
        if (includeCostPrice) item.quantity * item.unitCostSnapshot,
        tx.notes ?? '',
        tx.syncStatus.wire,
      ]);
    }
  }

  return _encodeCsvRows(rows, includeBom: includeBom);
}

/// Nama berkas CSV aman dengan stempel tanggal lokal.
String buildCsvFilename(String prefix, DateTime now) {
  final local = now.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${local.year}${two(local.month)}${two(local.day)}-${two(local.hour)}${two(local.minute)}';
  return 'stokflow-$prefix-$stamp.csv';
}
