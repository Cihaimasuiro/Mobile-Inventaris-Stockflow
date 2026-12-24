import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/domain/entities/product.dart';
import 'package:stokflow/presentation/catalog/product_tile.dart';

Product _product({String? barcode, String? category, int price = 1205000}) => Product(
  id: 'p-1',
  businessId: 'b-1',
  skuBarcode: barcode,
  category: category,
  name: 'Kopi Rilis',
  unit: 'pack',
  costPrice: 8500,
  sellingPrice: price,
  currentStock: 5,
  status: ProductStatus.active,
  syncStatus: SyncStatus.synced,
  createdAt: DateTime.utc(2026, 12, 21),
  updatedAt: DateTime.utc(2026, 12, 21),
);

/// Lebar 384dp dan skala teks 1,15 sama dengan HP Android kelas menengah tempat harga pernah terpotong.
Future<void> _pumpTile(WidgetTester tester, Product product, {double width = 384, double textScale = 1.15}) async {
  tester.view
    ..physicalSize = Size(width, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [ProductTile(product: product, onTap: () {})],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Harga harus berada di awal baris dan muat utuh; sisanya boleh terpotong.
void _expectPriceFullyVisible(WidgetTester tester, String price) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(price)),
  );
  expect(paragraph.text.toPlainText(), startsWith(price));
  final painter = TextPainter(
    text: TextSpan(text: price, style: paragraph.text.style),
    textDirection: TextDirection.ltr,
    textScaler: paragraph.textScaler,
  )..layout();
  addTearDown(painter.dispose);
  expect(painter.width, lessThanOrEqualTo(paragraph.size.width), reason: 'harga terpotong');
}

void main() {
  testWidgets('harga tampil utuh walau barcode dan kategori panjang', (tester) async {
    await _pumpTile(tester, _product(barcode: '8992753123456', category: 'Rumah Tangga'));

    _expectPriceFullyVisible(tester, 'Rp 1.205.000');
    expect(find.text('Rp 1.205.000 · 8992753123456 · Rumah Tangga', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tidak overflow pada layar 320dp', (tester) async {
    await _pumpTile(tester, _product(barcode: '8992753123456', category: 'Rumah Tangga', price: 9666), width: 320);

    _expectPriceFullyVisible(tester, 'Rp 9.666');
    expect(tester.takeException(), isNull);
  });

  testWidgets('produk arsip dan stok menipis tidak overflow dengan teks diperbesar di 320dp', (tester) async {
    final base = _product(barcode: '8992753123456', category: 'Rumah Tangga');
    for (final product in [base.copyWith(status: ProductStatus.archived), base.copyWith(minStock: 1000)]) {
      await _pumpTile(tester, product, width: 320, textScale: 1.6);

      expect(find.textContaining('Rp 1.205.000', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('tanpa barcode dan kategori hanya menampilkan harga', (tester) async {
    await _pumpTile(tester, _product(category: '  '));

    expect(find.text('Rp 1.205.000', findRichText: true), findsOneWidget);
  });
}
