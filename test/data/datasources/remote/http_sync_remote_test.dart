import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/constants/app_config.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/dio_client.dart';
import 'package:stokflow/data/datasources/remote/http_sync_remote.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/domain/entities/enums.dart';

typedef _Handler = ({int status, String body}) Function(RequestOptions options, Map<String, dynamic>? body);

class _RoutingAdapter implements HttpClientAdapter {
  _RoutingAdapter(this._handler);

  final _Handler _handler;
  final List<(RequestOptions, Map<String, dynamic>?)> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = options.data is Map<String, dynamic> ? options.data as Map<String, dynamic> : null;
    requests.add((options, data));
    final res = _handler(options, data);
    return ResponseBody.fromString(
      res.body,
      res.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final _config = AppConfig(
  apiBaseUrl: 'https://api.test/api',
  requestTimeout: const Duration(seconds: 5),
  syncInterval: const Duration(seconds: 30),
);

Dio _makeDio(_RoutingAdapter adapter) =>
    createDio(config: _config, readToken: () async => 'jwt-token', adapter: adapter);

void main() {
  test('pushProducts mengirim produk baru via POST /sync/push dan produk update via PUT tanpa current_stock', () async {
    final adapter = _RoutingAdapter((options, body) {
      if (options.method == 'POST' && options.path == '/sync/push') {
        return (
          status: 200,
          body: jsonEncode({
            'success': true,
            'data': {
              'synced_product_ids': ['p-new'],
              'synced_transaction_ids': <String>[],
              'failed_items': <Object>[],
            },
          }),
        );
      }
      if (options.method == 'PUT' && options.path == '/products/p-edit') {
        return (
          status: 200,
          body: jsonEncode({
            'success': true,
            'data': {'id': 'p-edit'},
          }),
        );
      }
      return (status: 404, body: '{"success":false}');
    });

    final remote = HttpSyncRemote(_makeDio(adapter));
    final now = DateTime.utc(2026, 12, 17, 10);
    final results = await remote.pushProducts([
      ProductPush(
        id: 'p-new',
        skuBarcode: '8991',
        name: 'Kopi Baru',
        unit: 'pcs',
        costPrice: 5000,
        sellingPrice: 8000,
        status: ProductStatus.active,
        initialStock: 10,
        createdAt: now,
        updatedAt: now,
      ),
      ProductPush(
        id: 'p-edit',
        skuBarcode: '8992',
        name: 'Kopi Lama Edit',
        unit: 'pcs',
        costPrice: 5500,
        sellingPrice: 9000,
        status: ProductStatus.archived,
        initialStock: null,
        createdAt: now,
        updatedAt: now,
      ),
    ]);

    expect(results.map((r) => (r.id, r.isOk)), [('p-new', true), ('p-edit', true)]);
    expect(adapter.requests, hasLength(2));

    // Request 1: batch create via /sync/push menyertakan current_stock
    final pushBody = adapter.requests[0].$2!;
    final pushedProducts = pushBody['products'] as List<Object?>;
    expect((pushedProducts.first as Map<String, dynamic>)['current_stock'], 10);

    // Request 2: update produk existing via PUT TIDAK menyertakan current_stock
    final putBody = adapter.requests[1].$2!;
    expect(putBody.containsKey('current_stock'), isFalse);
    expect(putBody['status'], 'ARCHIVED');
  });

  test('pushProducts mengembalikan PushItemResult.failed bila PUT mengembalikan 409 konflik barcode', () async {
    final adapter = _RoutingAdapter((options, body) {
      return (status: 409, body: jsonEncode({'success': false, 'message': 'Barcode sudah dipakai.'}));
    });

    final remote = HttpSyncRemote(_makeDio(adapter));
    final now = DateTime.utc(2026, 12, 17, 10);
    final results = await remote.pushProducts([
      ProductPush(
        id: 'p-dup',
        skuBarcode: '8991',
        name: 'Produk Duplikat',
        unit: 'pcs',
        costPrice: 1000,
        sellingPrice: 2000,
        status: ProductStatus.active,
        initialStock: null,
        createdAt: now,
        updatedAt: now,
      ),
    ]);

    expect(results, hasLength(1));
    expect(results.first.isOk, isFalse);
    expect(results.first.errorCode, 'Barcode sudah dipakai.');
  });

  test('pushTransactions memetakan synced_transaction_ids dan failed_items dengan benar', () async {
    final adapter = _RoutingAdapter((options, body) {
      return (
        status: 200,
        body: jsonEncode({
          'success': true,
          'data': {
            'synced_product_ids': <String>[],
            'synced_transaction_ids': ['tx-ok'],
            'failed_items': [
              {'id': 'tx-fail', 'entity': 'transaction', 'reason': 'Stok tidak mencukupi'},
            ],
          },
        }),
      );
    });

    final remote = HttpSyncRemote(_makeDio(adapter));
    final now = DateTime.utc(2026, 12, 17, 10);
    final results = await remote.pushTransactions([
      TransactionPush(
        id: 'tx-ok',
        number: 'TMJ01-2026-000001',
        type: TransactionType.stockIn,
        transactionAt: now,
        items: const [TransactionItemPush(id: 'i1', productId: 'p1', quantity: 5, unitCostSnapshot: 5000)],
      ),
      TransactionPush(
        id: 'tx-fail',
        number: 'TMJ01-2026-000002',
        type: TransactionType.stockOut,
        transactionAt: now,
        items: const [TransactionItemPush(id: 'i2', productId: 'p1', quantity: 999, unitCostSnapshot: 5000)],
      ),
    ]);

    expect(results, hasLength(2));
    expect(results[0].id, 'tx-ok');
    expect(results[0].isOk, isTrue);
    expect(results[1].id, 'tx-fail');
    expect(results[1].isOk, isFalse);
    expect(results[1].errorCode, 'Stok tidak mencukupi');
  });

  test('pull mem-parse respons Prisma camelCase dan string Decimal dari backend produksi', () async {
    final adapter = _RoutingAdapter((options, body) {
      expect(options.path, '/sync/pull');
      expect(options.queryParameters['last_synced_at'], '2026-12-17T09:00:00.000Z');
      return (
        status: 200,
        body: jsonEncode({
          'success': true,
          'data': {
            'server_time': '2026-12-17T10:49:32.686Z',
            'products': [
              {
                'id': 'p1',
                'businessId': 'b1',
                'skuBarcode': '8990001',
                'name': 'Kopi Susu',
                'unit': 'pcs',
                'costPrice': '5000',
                'sellingPrice': '8000.00',
                'currentStock': 15,
                'status': 'ACTIVE',
                'createdAt': '2026-12-17T10:49:25.921Z',
                'updatedAt': '2026-12-17T10:49:29.480Z',
              },
            ],
            'transactions': [
              {
                'id': 't1',
                'businessId': 'b1',
                'transactionNumber': 'TMJ01-2026-000001',
                'type': 'STOCK_IN',
                'notes': 'Restock',
                'createdBy': 'u1',
                'transactionAt': '2026-12-17T10:49:22.940Z',
                'createdAt': '2026-12-17T10:49:28.609Z',
                'items': [
                  {'id': 'i1', 'productId': 'p1', 'quantity': 5, 'unitCostSnapshot': '5000'},
                ],
              },
            ],
          },
        }),
      );
    });

    final remote = HttpSyncRemote(_makeDio(adapter));
    final page = await remote.pull(since: DateTime.utc(2026, 12, 17, 9));

    expect(page.serverTime, DateTime.utc(2026, 12, 17, 10, 49, 32, 686));
    expect(page.hasMore, isFalse);
    expect(page.products, hasLength(1));
    expect(page.products.first.costPrice, 5000);
    expect(page.products.first.sellingPrice, 8000);
    expect(page.products.first.currentStock, 15);
    expect(page.transactions, hasLength(1));
    expect(page.transactions.first.number, 'TMJ01-2026-000001');
    expect(page.transactions.first.items.first.unitCostSnapshot, 5000);
  });

  test('pull mem-parse cursor pagination snake_case BE terbaru dan mengirim limit 200', () async {
    final adapter = _RoutingAdapter((options, body) {
      expect(options.path, '/sync/pull');
      expect(options.queryParameters['limit'], 200);
      expect(options.queryParameters['cursor'], 'page-1-cur');
      return (
        status: 200,
        body: jsonEncode({
          'success': true,
          'data': {
            'server_time': '2026-12-17T11:46:07.133Z',
            'products': [
              {
                'id': 'p2',
                'business_id': 'b1',
                'sku_barcode': '8990002',
                'name': 'Teh Botol',
                'unit': 'pcs',
                'cost_price': 3500,
                'selling_price': 5000,
                'current_stock': 20,
                'status': 'ACTIVE',
                'created_at': '2026-12-17T10:00:00.000Z',
                'updated_at': '2026-12-17T11:00:00.000Z',
              },
            ],
            'transactions': <Object>[],
            'cursor': 'page-2-cur',
            'has_more': true,
          },
        }),
      );
    });

    final remote = HttpSyncRemote(_makeDio(adapter));
    final page = await remote.pull(cursor: 'page-1-cur');

    expect(page.hasMore, isTrue);
    expect(page.nextCursor, 'page-2-cur');
    expect(page.products.single.costPrice, 3500);
    expect(page.products.single.currentStock, 20);
  });

  test('pull melempar UnauthorizedException saat backend mengembalikan 401', () async {
    final adapter = _RoutingAdapter((_, _) => (status: 401, body: '{"success":false,"message":"Token kedaluwarsa"}'));
    final remote = HttpSyncRemote(_makeDio(adapter));

    await expectLater(remote.pull(), throwsA(isA<UnauthorizedException>()));
  });

  test(
    'pushProducts & pushTransactions memecah batch saat HTTP 500 parsial agar item sehat tetap tersinkron',
    () async {
      final adapter = _RoutingAdapter((options, body) {
        if (options.method == 'POST' && options.path == '/sync/push') {
          final txs = (body?['transactions'] as List<Object?>? ?? const []).cast<Map<String, dynamic>>();
          if (txs.any((t) => t['id'] == 'tx-poison')) {
            return (status: 500, body: '{"success":false,"message":"Internal Server Error"}');
          }
          return (
            status: 200,
            body: jsonEncode({
              'success': true,
              'data': {
                'synced_product_ids': <String>[],
                'synced_transaction_ids': [for (final t in txs) t['id']],
                'failed_items': <Object>[],
              },
            }),
          );
        }
        if (options.method == 'PUT' && options.path == '/products/p-poison') {
          return (status: 500, body: '{"success":false}');
        }
        if (options.method == 'PUT' && options.path == '/products/p-healthy') {
          return (status: 200, body: '{"success":true,"data":{"id":"p-healthy"}}');
        }
        return (status: 404, body: '{"success":false}');
      });

      final remote = HttpSyncRemote(_makeDio(adapter));
      final now = DateTime.utc(2026, 12, 22, 10);

      final txResults = await remote.pushTransactions([
        TransactionPush(
          id: 'tx-poison',
          number: 'TMJ01-2026-000001',
          type: TransactionType.stockIn,
          transactionAt: now,
          items: const [TransactionItemPush(id: 'i1', productId: 'p1', quantity: 1, unitCostSnapshot: 1000)],
        ),
        TransactionPush(
          id: 'tx-healthy',
          number: 'TMJ01-2026-000002',
          type: TransactionType.stockIn,
          transactionAt: now,
          items: const [TransactionItemPush(id: 'i2', productId: 'p1', quantity: 2, unitCostSnapshot: 1000)],
        ),
      ]);
      expect(txResults.firstWhere((r) => r.id == 'tx-healthy').isOk, isTrue);
      expect(txResults.firstWhere((r) => r.id == 'tx-poison').isOk, isFalse);
      expect(txResults.firstWhere((r) => r.id == 'tx-poison').errorCode, 'SERVER_ERROR');

      final prodResults = await remote.pushProducts([
        ProductPush(
          id: 'p-poison',
          name: 'Produk Rusak',
          unit: 'pcs',
          costPrice: 1000,
          sellingPrice: 2000,
          status: ProductStatus.active,
          initialStock: null,
          createdAt: now,
          updatedAt: now,
        ),
        ProductPush(
          id: 'p-healthy',
          name: 'Produk Sehat',
          unit: 'pcs',
          costPrice: 1000,
          sellingPrice: 2000,
          status: ProductStatus.active,
          initialStock: null,
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      expect(prodResults.firstWhere((r) => r.id == 'p-healthy').isOk, isTrue);
      expect(prodResults.firstWhere((r) => r.id == 'p-poison').isOk, isFalse);
      expect(prodResults.firstWhere((r) => r.id == 'p-poison').errorCode, 'SERVER_ERROR');
    },
  );

  test(
    'pushProducts & pushTransactions memecah batch saat HTTP 500 parsial agar item sehat tetap tersinkron',
    () async {
      final adapter = _RoutingAdapter((options, body) {
        if (options.method == 'POST' && options.path == '/sync/push') {
          final txs = (body?['transactions'] as List<Object?>? ?? const []).cast<Map<String, dynamic>>();
          if (txs.any((t) => t['id'] == 'tx-poison')) {
            return (status: 500, body: '{"success":false,"message":"Internal Server Error"}');
          }
          return (
            status: 200,
            body: jsonEncode({
              'success': true,
              'data': {
                'synced_product_ids': <String>[],
                'synced_transaction_ids': [for (final t in txs) t['id']],
                'failed_items': <Object>[],
              },
            }),
          );
        }
        if (options.method == 'PUT' && options.path == '/products/p-poison') {
          return (status: 500, body: '{"success":false}');
        }
        if (options.method == 'PUT' && options.path == '/products/p-healthy') {
          return (status: 200, body: '{"success":true,"data":{"id":"p-healthy"}}');
        }
        return (status: 404, body: '{"success":false}');
      });

      final remote = HttpSyncRemote(_makeDio(adapter));
      final now = DateTime.utc(2026, 12, 22, 10);

      final txResults = await remote.pushTransactions([
        TransactionPush(
          id: 'tx-poison',
          number: 'TMJ01-2026-000001',
          type: TransactionType.stockIn,
          transactionAt: now,
          items: const [TransactionItemPush(id: 'i1', productId: 'p1', quantity: 1, unitCostSnapshot: 1000)],
        ),
        TransactionPush(
          id: 'tx-healthy',
          number: 'TMJ01-2026-000002',
          type: TransactionType.stockIn,
          transactionAt: now,
          items: const [TransactionItemPush(id: 'i2', productId: 'p1', quantity: 2, unitCostSnapshot: 1000)],
        ),
      ]);
      expect(txResults.firstWhere((r) => r.id == 'tx-healthy').isOk, isTrue);
      expect(txResults.firstWhere((r) => r.id == 'tx-poison').isOk, isFalse);
      expect(txResults.firstWhere((r) => r.id == 'tx-poison').errorCode, 'SERVER_ERROR');

      final prodResults = await remote.pushProducts([
        ProductPush(
          id: 'p-poison',
          name: 'Produk Rusak',
          unit: 'pcs',
          costPrice: 1000,
          sellingPrice: 2000,
          status: ProductStatus.active,
          initialStock: null,
          createdAt: now,
          updatedAt: now,
        ),
        ProductPush(
          id: 'p-healthy',
          name: 'Produk Sehat',
          unit: 'pcs',
          costPrice: 1000,
          sellingPrice: 2000,
          status: ProductStatus.active,
          initialStock: null,
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      expect(prodResults.firstWhere((r) => r.id == 'p-healthy').isOk, isTrue);
      expect(prodResults.firstWhere((r) => r.id == 'p-poison').isOk, isFalse);
      expect(prodResults.firstWhere((r) => r.id == 'p-poison').errorCode, 'SERVER_ERROR');
    },
  );
}
