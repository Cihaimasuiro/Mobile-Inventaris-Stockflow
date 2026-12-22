import 'package:dio/dio.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/api_error_mapper.dart';
import 'package:stokflow/data/datasources/remote/sync_remote.dart';
import 'package:stokflow/domain/entities/enums.dart';

/// Implementasi [SyncRemote] terhadap Stockflow REST API (`/api/sync/push`, `/api/sync/pull`,
/// dan `PUT /api/products/{id}` untuk pembaruan produk yang sudah dikenal server).
class HttpSyncRemote implements SyncRemote {
  HttpSyncRemote(this._dio);

  final Dio _dio;

  @override
  Future<List<PushItemResult>> pushProducts(List<ProductPush> products) async {
    if (products.isEmpty) return const [];

    // Produk baru (belum pernah diterima server, initialStock != null) dikirim batch lewat
    // `/sync/push` beserta `current_stock`. Produk yang sudah dikenal server diperbarui lewat
    // `PUT /products/{id}` tanpa `current_stock` agar stok server tidak tertimpa menjadi 0.
    final created = <ProductPush>[];
    final updated = <ProductPush>[];
    for (final p in products) {
      if (p.initialStock != null) {
        created.add(p);
      } else {
        updated.add(p);
      }
    }

    final results = <PushItemResult>[];
    final serverErroredUpdateIds = <String>[];
    NetworkException? lastServerError;

    if (created.isNotEmpty) {
      results.addAll(await _pushCreatedProducts(created));
    }

    for (final p in updated) {
      try {
        await guardApi(
          () => _dio.put<Map<String, dynamic>>(
            '/products/${p.id}',
            data: {
              'name': p.name,
              'sku_barcode': p.skuBarcode,
              'unit': p.unit,
              'cost_price': p.costPrice,
              'selling_price': p.sellingPrice,
              'status': p.status.wire,
            },
          ),
        );
        results.add(PushItemResult.ok(p.id));
      } on ValidationException catch (e) {
        results.add(PushItemResult.failed(p.id, e.message));
      } on ConflictException catch (e) {
        results.add(PushItemResult.failed(p.id, e.message));
      } on NotFoundException catch (e) {
        results.add(PushItemResult.failed(p.id, e.message));
      } on NetworkException catch (e) {
        if (!e.isServerError) rethrow;
        lastServerError = e;
        serverErroredUpdateIds.add(p.id);
      }
    }

    if (serverErroredUpdateIds.isNotEmpty) {
      // Jika ada item lain yang berhasil direspons server, 5xx hanya terjadi pada item tertentu (poison pill).
      if (results.isNotEmpty) {
        for (final id in serverErroredUpdateIds) {
          results.add(PushItemResult.failed(id, 'SERVER_ERROR'));
        }
      } else {
        throw lastServerError!;
      }
    }

    return results;
  }

  Future<List<PushItemResult>> _pushCreatedProducts(List<ProductPush> created) async {
    Future<List<PushItemResult>> send(List<ProductPush> batch) async {
      final response = await guardApi(
        () => _dio.post<Map<String, dynamic>>(
          '/sync/push',
          data: {
            'products': [
              for (final p in batch)
                {
                  'id': p.id,
                  'sku_barcode': ?p.skuBarcode,
                  'name': p.name,
                  'unit': p.unit,
                  'cost_price': p.costPrice,
                  'selling_price': p.sellingPrice,
                  'current_stock': p.initialStock,
                  'status': p.status.wire,
                  'created_at': p.createdAt.toUtc().toIso8601String(),
                  'updated_at': p.updatedAt.toUtc().toIso8601String(),
                },
            ],
            'transactions': const <Object>[],
          },
        ),
      );
      return _parsePushResults(response.data, entity: 'product', syncedKey: 'synced_product_ids');
    }

    try {
      return await send(created);
    } on NetworkException catch (e) {
      if (!e.isServerError || created.length <= 1) rethrow;
      // Isolasi item bermasalah: kirim satu per satu agar item sehat di batch yang sama tetap tersinkron.
      final results = <PushItemResult>[];
      final failedIds = <String>[];
      for (final item in created) {
        try {
          results.addAll(await send([item]));
        } on NetworkException catch (inner) {
          if (!inner.isServerError) rethrow;
          failedIds.add(item.id);
        }
      }
      if (results.isEmpty) rethrow;
      for (final id in failedIds) {
        results.add(PushItemResult.failed(id, 'SERVER_ERROR'));
      }
      return results;
    }
  }

  @override
  Future<List<PushItemResult>> pushTransactions(List<TransactionPush> transactions) async {
    if (transactions.isEmpty) return const [];

    Future<List<PushItemResult>> send(List<TransactionPush> batch) async {
      final response = await guardApi(
        () => _dio.post<Map<String, dynamic>>(
          '/sync/push',
          data: {
            'products': const <Object>[],
            'transactions': [
              for (final t in batch)
                {
                  'id': t.id,
                  'transaction_number': t.number,
                  'type': t.type.wire,
                  'notes': ?t.notes,
                  'transaction_at': t.transactionAt.toUtc().toIso8601String(),
                  'items': [
                    for (final i in t.items)
                      {
                        'id': i.id,
                        'product_id': i.productId,
                        'quantity': i.quantity,
                        'unit_cost_snapshot': i.unitCostSnapshot,
                      },
                  ],
                },
            ],
          },
        ),
      );
      return _parsePushResults(response.data, entity: 'transaction', syncedKey: 'synced_transaction_ids');
    }

    try {
      return await send(transactions);
    } on NetworkException catch (e) {
      if (!e.isServerError || transactions.length <= 1) rethrow;
      final results = <PushItemResult>[];
      final failedIds = <String>[];
      for (final tx in transactions) {
        try {
          results.addAll(await send([tx]));
        } on NetworkException catch (inner) {
          if (!inner.isServerError) rethrow;
          failedIds.add(tx.id);
        }
      }
      if (results.isEmpty) rethrow;
      for (final id in failedIds) {
        results.add(PushItemResult.failed(id, 'SERVER_ERROR'));
      }
      return results;
    }
  }

  @override
  Future<PullPage> pull({DateTime? since, String? cursor}) async {
    final response = await guardApi(
      () => _dio.get<Map<String, dynamic>>(
        '/sync/pull',
        queryParameters: {
          if (since != null) 'last_synced_at': since.toUtc().toIso8601String(),
          'cursor': ?cursor,
          'limit': 200,
        },
      ),
    );

    final data = _asMap(response.data?['data']);
    final serverTimeRaw = _readString(data, 'server_time', 'serverTime');
    final serverTime = serverTimeRaw != null ? DateTime.parse(serverTimeRaw).toUtc() : DateTime.now().toUtc();

    final products = [for (final raw in _asList(data['products'])) _parseProduct(_asMap(raw))];
    final transactions = [for (final raw in _asList(data['transactions'])) _parseTransaction(_asMap(raw))];

    final hasMore = _readBool(data, 'has_more', 'hasMore') ?? false;
    final nextCursor = _readString(data, 'cursor', 'next_cursor', 'nextCursor');

    return PullPage(
      serverTime: serverTime,
      products: products,
      transactions: transactions,
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }

  List<PushItemResult> _parsePushResults(
    Map<String, dynamic>? body, {
    required String entity,
    required String syncedKey,
  }) {
    final data = _asMap(body?['data']);
    final results = <PushItemResult>[];

    for (final raw in _asList(data[syncedKey])) {
      if (raw is String && raw.isNotEmpty) {
        results.add(PushItemResult.ok(raw));
      } else if (raw is Map<String, dynamic>) {
        final id = _readString(raw, 'id');
        if (id != null && id.isNotEmpty) {
          results.add(PushItemResult.ok(id, serverNumber: _readString(raw, 'transaction_number', 'transactionNumber')));
        }
      }
    }

    for (final raw in _asList(data['failed_items'])) {
      final item = _asMap(raw);
      final itemEntity = _readString(item, 'entity');
      if (itemEntity != null && itemEntity != entity) continue;
      final id = _readString(item, 'id');
      if (id == null || id.isEmpty) continue;
      final reason = _readString(item, 'reason', 'error_code', 'errorCode', 'message') ?? 'SYNC_REJECTED';
      results.add(PushItemResult.failed(id, reason));
    }

    return results;
  }

  PulledProduct _parseProduct(Map<String, dynamic> map) {
    return PulledProduct(
      id: _requireString(map, 'id'),
      businessId: _requireString(map, 'businessId', 'business_id'),
      skuBarcode: _readString(map, 'skuBarcode', 'sku_barcode'),
      name: _requireString(map, 'name'),
      category: _readString(map, 'category', 'category_name', 'categoryName'),
      unit: _requireString(map, 'unit'),
      costPrice: _parseInt(map['costPrice'] ?? map['cost_price']),
      sellingPrice: _parseInt(map['sellingPrice'] ?? map['selling_price']),
      currentStock: _parseInt(map['currentStock'] ?? map['current_stock']),
      status: ProductStatus.fromWire(_readString(map, 'status') ?? ProductStatus.active.wire),
      createdAt: DateTime.parse(_requireString(map, 'createdAt', 'created_at')).toUtc(),
      updatedAt: DateTime.parse(_requireString(map, 'updatedAt', 'updated_at')).toUtc(),
    );
  }

  PulledTransaction _parseTransaction(Map<String, dynamic> map) {
    final rawItems = _asList(map['items']);
    return PulledTransaction(
      id: _requireString(map, 'id'),
      businessId: _requireString(map, 'businessId', 'business_id'),
      number: _requireString(map, 'transactionNumber', 'transaction_number'),
      type: TransactionType.fromWire(_requireString(map, 'type')),
      notes: _readString(map, 'notes'),
      createdBy: _requireString(map, 'createdBy', 'created_by'),
      transactionAt: DateTime.parse(_requireString(map, 'transactionAt', 'transaction_at')).toUtc(),
      createdAt: DateTime.parse(_requireString(map, 'createdAt', 'created_at')).toUtc(),
      items: [
        for (final raw in rawItems)
          () {
            final item = _asMap(raw);
            return PulledItem(
              id: _readString(item, 'id'),
              productId: _requireString(item, 'productId', 'product_id'),
              quantity: _parseInt(item['quantity']),
              unitCostSnapshot: _parseInt(item['unitCostSnapshot'] ?? item['unit_cost_snapshot']),
            );
          }(),
      ],
    );
  }

  static Map<String, dynamic> _asMap(Object? value) =>
      value is Map<String, dynamic> ? value : const <String, dynamic>{};

  static List<Object?> _asList(Object? value) => value is List<Object?> ? value : const <Object?>[];

  static String? _readString(Map<String, dynamic> map, String k1, [String? k2, String? k3, String? k4]) {
    for (final key in [k1, ?k2, ?k3, ?k4]) {
      final v = map[key];
      if (v is String) return v;
    }
    return null;
  }

  static String _requireString(Map<String, dynamic> map, String k1, [String? k2]) {
    final value = _readString(map, k1, k2);
    if (value == null || value.isEmpty) {
      throw UnexpectedException('Format data sinkronisasi tidak lengkap ($k1).');
    }
    return value;
  }

  static bool? _readBool(Map<String, dynamic> map, String k1, [String? k2]) {
    for (final key in [k1, ?k2]) {
      final v = map[key];
      if (v is bool) return v;
    }
    return null;
  }

  /// Backend Prisma mengirim tipe Decimal sebagai String (mis. `"5000"` atau `"5000.00"`).
  static int _parseInt(Object? value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      final parsed = num.tryParse(value.trim());
      if (parsed != null) return parsed.round();
    }
    throw UnexpectedException('Nilai angka sinkronisasi tidak valid.');
  }
}
