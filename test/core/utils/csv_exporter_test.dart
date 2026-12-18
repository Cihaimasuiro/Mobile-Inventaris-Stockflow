import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/utils/csv_exporter.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/domain/entities/stock_transaction.dart';

void main() {
  final now = DateTime.utc(2026, 12, 18, 3, 30);

  Product sampleProduct({
    String id = 'p-1',
    String name = 'Kopi Susu, 250ml',
    String? category = 'Minuman',
    int cost = 8500,
    int sell = 15000,
    int stock = 10,
  }) => Product(
    id: id,
    businessId: 'biz-1',
    skuBarcode: '8992753123456',
    name: name,
    category: category,
    unit: 'pcs',
    costPrice: cost,
    sellingPrice: sell,
    currentStock: stock,
    status: ProductStatus.active,
    syncStatus: SyncStatus.synced,
    createdAt: now,
    updatedAt: now,
  );

  group('escapeCsvCell', () {
    test('melindungi dari CSV formula injection (=, +, -, @, tab)', () {
      expect(escapeCsvCell('=CMD("calc")'), '"\'=CMD(""calc"")"');
      expect(escapeCsvCell('+1+1'), "'+1+1");
      expect(escapeCsvCell('-2+3'), "'-2+3");
      expect(escapeCsvCell('@SUM(A1:A2)'), "'@SUM(A1:A2)");
      expect(escapeCsvCell('Biasa, "tanpa" formula'), '"Biasa, ""tanpa"" formula"');
    });
  });

  group('buildStockCsv', () {
    test('menghasilkan UTF-8 BOM, kolom modal & nilai aset saat includeCostPrice true', () {
      final csv = buildStockCsv([sampleProduct()], includeCostPrice: true);

      expect(csv.startsWith('\uFEFF'), isTrue);
      final lines = csv.substring(1).split('\r\n');
      expect(lines.length, 2);
      expect(lines.first, contains('Harga Modal'));
      expect(lines.first, contains('Nilai Modal Aset'));
      expect(lines.last, contains('"Kopi Susu, 250ml"'));
      expect(lines.last, contains(',Minuman,pcs,10,8500,15000,85000,150000,ACTIVE,SYNCED'));
    });

    test('menghilangkan kolom harga modal dan nilai modal saat includeCostPrice false (RBAC STAFF)', () {
      final csv = buildStockCsv([sampleProduct(cost: 98765)], includeCostPrice: false, includeBom: false);
      expect(csv, isNot(contains('Harga Modal')));
      expect(csv, isNot(contains('Nilai Modal Aset')));
      expect(csv, isNot(contains('98765')));
    });
  });

  group('buildTransactionCsv', () {
    test('meratakan transaksi multi-item dan menghormati flag includeCostPrice', () {
      final tx = StockTransaction(
        id: 'tx-1',
        businessId: 'biz-1',
        number: 'TMJ01-2026-000001',
        type: TransactionType.stockIn,
        notes: '=HYPERLINK("http://evil")',
        createdBy: 'u-1',
        transactionAt: now,
        createdAt: now,
        syncStatus: SyncStatus.pending,
        items: const [
          StockTransactionItem(
            id: 'i-1',
            productId: 'p-1',
            productName: 'Kopi Susu',
            unit: 'pcs',
            quantity: 4,
            unitCostSnapshot: 8500,
          ),
          StockTransactionItem(
            id: 'i-2',
            productId: 'p-2',
            productName: 'Gula Pasir',
            unit: 'kg',
            quantity: 2,
            unitCostSnapshot: 15000,
          ),
        ],
      );

      final ownerCsv = buildTransactionCsv([tx], includeCostPrice: true, includeBom: false);
      final ownerLines = ownerCsv.split('\r\n');
      expect(ownerLines.length, 3);
      expect(ownerLines[0], contains('Harga Modal Snapshot'));
      expect(ownerLines[1], contains(',4,8500,34000,'));
      expect(ownerLines[1], contains('"\'=HYPERLINK(""http://evil"")"'));
      expect(ownerLines[2], contains(',2,15000,30000,'));

      final staffCsv = buildTransactionCsv([tx], includeCostPrice: false, includeBom: false);
      expect(staffCsv, isNot(contains('Harga Modal Snapshot')));
      expect(staffCsv, isNot(contains('8500')));
      expect(staffCsv, isNot(contains('34000')));
    });
  });

  test('buildCsvFilename membentuk nama berkas aman dengan ekstensi .csv', () {
    final name = buildCsvFilename('stok', DateTime(2026, 12, 18, 9, 5));
    expect(name, 'stokflow-stok-20261218-0905.csv');
  });
}
