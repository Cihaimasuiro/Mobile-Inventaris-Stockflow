import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/network/api_error_mapper.dart';

void main() {
  group('parseFieldErrors (format Zod "path: pesan" dari backend)', () {
    test('memetakan Required ke teks Indonesia dan snake_case ke camelCase', () {
      final fields = parseFieldErrors(['name: Required', 'business_code: Required']);

      expect(fields, {'name': 'Wajib diisi.', 'businessCode': 'Wajib diisi.'});
    });

    test('pesan Zod Inggris dipetakan ke teks Indonesia, tidak pernah menampilkan teks Inggris mentah', () {
      final fields = parseFieldErrors([
        'email: Invalid email',
        'id: Invalid uuid',
        'password: String must contain at least 8 character(s)',
        'name: String must contain at most 5 character(s)',
        'quantity: Expected number, received string',
        'stock: Number must be greater than 0',
      ]);

      expect(fields['email'], 'Email tidak valid.');
      expect(fields['identifier'], 'Email tidak valid.');
      expect(fields['id'], 'ID tidak valid.');
      expect(fields['password'], 'Terlalu pendek.');
      expect(fields['name'], 'Terlalu panjang.');
      expect(fields['quantity'], 'Format tidak sesuai.');
      expect(fields['stock'], 'Tidak valid.');
    });

    test('pesan Bahasa Indonesia yang bersih dipertahankan dan phone/email dipetakan ke identifier', () {
      final fields = parseFieldErrors([
        'name: Nama produk wajib diisi.',
        'phone: Nomor HP hanya boleh angka.',
        'notes: TypeError: internal stack trace',
      ]);

      expect(fields['name'], 'Nama produk wajib diisi.');
      expect(fields['phone'], 'Nomor HP hanya boleh angka.');
      expect(fields['identifier'], 'Nomor HP hanya boleh angka.');
      expect(fields['notes'], 'Tidak valid.');
    });

    test('kesalahan pertama per field dipakai; elemen tanpa path dan non-string diabaikan', () {
      final fields = parseFieldErrors(['name: Required', 'name: Invalid uuid', 'tanpa pemisah', 42, null]);

      expect(fields, {'name': 'Wajib diisi.'});
    });

    test('path bersarang dipertahankan', () {
      expect(parseFieldErrors(['items.0.product_id: Required']), {'items.0.productId': 'Wajib diisi.'});
    });
  });

  group('mapHttpFailure', () {
    test('400 validasi Zod -> ValidationException per field', () {
      final e = mapHttpFailure(
        statusCode: 400,
        data: {
          'success': false,
          'message': 'Validasi input gagal.',
          'errors': ['identifier: Required', 'password: Required'],
        },
      );

      expect(e, isA<ValidationException>());
      expect((e as ValidationException).fieldErrors.keys, ['identifier', 'password']);
    });

    test('400 tanpa field (mis. stok tidak mencukupi) memakai pesan server sebagai kesalahan umum', () {
      final e = mapHttpFailure(statusCode: 400, data: {'message': 'Stok tidak mencukupi', 'errors': <Object?>[]});

      expect((e as ValidationException).fieldErrors, {'_': 'Stok tidak mencukupi'});
    });

    test('401, 404, 409 dipetakan ke exception yang sesuai', () {
      expect(mapHttpFailure(statusCode: 401), isA<UnauthorizedException>());
      expect(mapHttpFailure(statusCode: 404), isA<NotFoundException>());
      expect(mapHttpFailure(statusCode: 409), isA<ConflictException>());
      expect(
        mapHttpFailure(statusCode: 401, data: {'message': 'Identitas atau kata sandi salah.'}).message,
        'Identitas atau kata sandi salah.',
      );
    });

    test('403 dipetakan ke BusinessInactiveException bila toko tidak aktif/ditangguhkan, selain itu Akses ditolak', () {
      expect(mapHttpFailure(statusCode: 403, data: {'code': 'BUSINESS_INACTIVE'}), isA<BusinessInactiveException>());
      expect(
        mapHttpFailure(statusCode: 403, data: {'message': 'Layanan toko tidak aktif.'}),
        isA<BusinessInactiveException>(),
      );
      expect(
        mapHttpFailure(statusCode: 403, data: {'message': 'Business suspended'}),
        isA<BusinessInactiveException>(),
      );

      final generic403 = mapHttpFailure(statusCode: 403, data: {'message': 'Forbidden'});
      expect(generic403, isA<UnauthorizedException>());
      expect(generic403.message, 'Akses ditolak.');

      final empty403 = mapHttpFailure(statusCode: 403);
      expect(empty403, isA<UnauthorizedException>());
      expect(empty403.message, 'Akses ditolak.');
    });

    test(
      'pesan server yang terlalu panjang dipotong <= 200 karakter, dan pesan teknis/kosong diganti fallback aman',
      () {
        final longMessage = 'Pesan validasi panjang ' * 20;
        final truncated = mapHttpFailure(statusCode: 409, data: {'message': longMessage});
        expect(truncated.message.length, lessThanOrEqualTo(200));

        final technical = mapHttpFailure(
          statusCode: 401,
          data: {'message': 'TypeError: Cannot read properties of undefined (reading jwt)'},
        );
        expect(technical.message, const UnauthorizedException().message);

        final blank = mapHttpFailure(statusCode: 404, data: {'message': '   \n\t  '});
        expect(blank.message, const NotFoundException().message);
      },
    );

    test('408, 429, 5xx, dan tanpa status dianggap masalah jaringan; hanya 500 yang menandai isServerError', () {
      for (final code in [null, 408, 429, 502, 503, 504]) {
        final mapped = mapHttpFailure(statusCode: code);
        expect(mapped, isA<NetworkException>(), reason: '$code');
        expect((mapped as NetworkException).isServerError, isFalse, reason: '$code bukan kandidat poison pill');
      }
      final http500 = mapHttpFailure(statusCode: 500);
      expect(http500, isA<NetworkException>());
      expect((http500 as NetworkException).isServerError, isTrue);
    });

    test('status tak terduga -> UnexpectedException dengan cause teredaksi, body non-Map tidak membuat crash', () {
      final e = mapHttpFailure(statusCode: 418, data: 'teks rahasia');
      expect(e, isA<UnexpectedException>());
      expect((e as UnexpectedException).cause, 'status=418');
    });
  });

  group('mapDioException dan guardApi', () {
    final options = RequestOptions(path: '/x');

    test('timeout dan connectionError -> NetworkException', () {
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.connectionError,
      ]) {
        expect(mapDioException(DioException(requestOptions: options, type: type)), isA<NetworkException>());
      }
    });

    test('badResponse memakai status dan body', () {
      final e = mapDioException(
        DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response<Object?>(requestOptions: options, statusCode: 409, data: {'message': 'Kode bisnis ada'}),
        ),
      );

      expect(e, isA<ConflictException>());
      expect(e.message, 'Kode bisnis ada');
    });

    test(
      'unknown dengan SocketException -> NetworkException; selain itu UnexpectedException dengan cause teredaksi',
      () {
        final authedOptions = RequestOptions(
          path: '/products?secret=123',
          headers: {'Authorization': 'Bearer super.secret.jwt'},
        );
        final socket = DioException(
          requestOptions: authedOptions,
          type: DioExceptionType.unknown,
          error: const SocketException('putus'),
        );
        final other = DioException(
          requestOptions: authedOptions,
          type: DioExceptionType.unknown,
          error: StateError('x'),
        );
        final cancel = DioException(requestOptions: authedOptions, type: DioExceptionType.cancel);
        final badResp = DioException(
          requestOptions: authedOptions,
          type: DioExceptionType.badResponse,
          response: Response<Object?>(requestOptions: authedOptions, statusCode: 418, data: {'secret': 'xyz'}),
        );

        expect(mapDioException(socket), isA<NetworkException>());

        for (final mapped in [mapDioException(other), mapDioException(cancel), mapDioException(badResp)]) {
          expect(mapped, isA<UnexpectedException>());
          final cause = (mapped as UnexpectedException).cause;
          expect(cause, isA<String>());
          expect(cause, isNot(contains('super.secret.jwt')));
          expect(cause, isNot(contains('Bearer')));
          expect(cause, isNot(contains('secret=123')));
          expect(cause, contains('path=/products'));
        }
      },
    );

    test('guardApi mengubah DioException menjadi AppException dan meneruskan hasil sukses', () async {
      expect(await guardApi(() async => 42), 42);

      await expectLater(
        guardApi<int>(() => throw DioException(requestOptions: options, type: DioExceptionType.connectionTimeout)),
        throwsA(isA<NetworkException>()),
      );
    });
  });
}
