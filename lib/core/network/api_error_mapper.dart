import 'dart:io';

import 'package:dio/dio.dart';
import 'package:stokflow/core/errors/app_exception.dart';

const int _maxServerMessageLength = 200;

final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]+');
final RegExp _whitespaceRun = RegExp(r'\s+');
final RegExp _technicalPattern = RegExp(
  r'(?:exception|error:|typeerror|syntaxerror|referenceerror|sqlstate|prisma|sequelize|'
  r'econnrefused|enotfound|etimedout|node_modules|<html|<!doctype|<script|'
  r'\bselect\b.+\bfrom\b|\binsert\b.+\binto\b|\bupdate\b.+\bset\b|\bdelete\b.+\bfrom\b|'
  r'\bdrop\s+table\b|\bstack\b\s*:|\bat\s+\S+\s*\(|bearer\s+[a-z0-9\-_.]+|\bjwt\b)',
  caseSensitive: false,
);
final RegExp _englishZodPattern = RegExp(
  r'^(?:invalid\b|expected\b|required$|string must\b|number must\b|array must\b|'
  r'set must\b|date must\b|bigint must\b|too small\b|too big\b|unrecognized key)|'
  r'\b(?:must be|must contain|received\s+\w+|is required|cannot be|should be|not a valid)\b',
  caseSensitive: false,
);

/// Sanitasi pesan mentah dari server: buang karakter kontrol, tolak teks teknis/stack trace,
/// dan potong maksimal [_maxServerMessageLength] karakter.
String? _sanitizeServerMessage(String? raw) {
  if (raw == null) return null;
  final cleaned = raw.replaceAll(_controlChars, ' ').replaceAll(_whitespaceRun, ' ').trim();
  if (cleaned.isEmpty) return null;
  if (_technicalPattern.hasMatch(cleaned)) return null;
  if (cleaned.length <= _maxServerMessageLength) return cleaned;
  return '${cleaned.substring(0, _maxServerMessageLength - 1).trimRight()}…';
}

/// Pesan Zod dari backend berbahasa Inggris ("Required"). Petakan pesan Inggris ke teks Indonesia,
/// tetapi pertahankan pesan Bahasa Indonesia yang sudah bersih dari server.
String _indonesianFieldMessage(String raw) {
  final zod = raw.trim();
  if (zod == 'Required') return 'Wajib diisi.';
  if (zod.startsWith('Invalid email')) return 'Email tidak valid.';
  if (zod.startsWith('Invalid uuid')) return 'ID tidak valid.';
  if (zod.contains('at least')) return 'Terlalu pendek.';
  if (zod.contains('at most')) return 'Terlalu panjang.';
  if (zod.startsWith('Expected')) return 'Format tidak sesuai.';
  if (_englishZodPattern.hasMatch(zod)) return 'Tidak valid.';
  return _sanitizeServerMessage(zod) ?? 'Tidak valid.';
}

String _camelCase(String path) => path.replaceAllMapped(RegExp(r'_([a-z])'), (m) => m.group(1)!.toUpperCase());

/// `["name: Required", "business_code: Required"]` -> `{name: Wajib diisi., businessCode: Wajib diisi.}`.
/// Elemen tanpa `path: ` diabaikan. Kesalahan pertama per field yang dipakai.
/// Field `email` dan `phone` juga dipetakan ke `identifier` agar tampil di input akun tunggal.
Map<String, String> parseFieldErrors(Iterable<Object?> errors) {
  final result = <String, String>{};
  for (final raw in errors) {
    if (raw is! String) continue;
    final split = raw.indexOf(': ');
    if (split <= 0) continue;
    final key = _camelCase(raw.substring(0, split));
    final message = _indonesianFieldMessage(raw.substring(split + 2));
    result.putIfAbsent(key, () => message);
    if (key == 'email' || key == 'phone') {
      result.putIfAbsent('identifier', () => message);
    }
  }
  return result;
}

bool _isBusinessInactive(Map<String, dynamic> body, String? rawMessage, List<Object?> errors) {
  final candidates = <String>[
    if (body['code'] is String) body['code'] as String,
    if (body['errorCode'] is String) body['errorCode'] as String,
    if (body['error_code'] is String) body['error_code'] as String,
    ?rawMessage,
    for (final error in errors)
      if (error is String) error,
  ];
  for (final text in candidates) {
    final lower = text.toLowerCase();
    if (lower.contains('business_inactive') ||
        lower.contains('business_suspended') ||
        lower.contains('inactive') ||
        lower.contains('suspend') ||
        lower.contains('tidak aktif') ||
        lower.contains('nonaktif') ||
        lower.contains('dinonaktifkan') ||
        lower.contains('ditangguhkan')) {
      return true;
    }
  }
  return false;
}

/// Ringkasan aman untuk [UnexpectedException.cause] tanpa header Authorization, token, atau body.
String _redactedDioSummary(DioException e) {
  final status = e.response?.statusCode;
  final path = e.requestOptions.uri.path.isNotEmpty ? e.requestOptions.uri.path : e.requestOptions.path;
  return 'dio=${e.type.name} status=${status ?? 'none'} path=$path';
}

/// Envelope backend: `{success, message, data?, errors?[]}`. Fungsi murni agar mudah dites.
AppException mapHttpFailure({required int? statusCode, Object? data}) {
  final body = data is Map<String, dynamic> ? data : const <String, dynamic>{};
  final rawMessage = body['message'] is String ? body['message'] as String : null;
  final message = _sanitizeServerMessage(rawMessage);
  final errors = body['errors'] is List<Object?> ? body['errors'] as List<Object?> : const <Object?>[];

  switch (statusCode) {
    case 400:
      final fields = parseFieldErrors(errors);
      return ValidationException(fields.isNotEmpty ? fields : {'_': message ?? 'Data tidak valid.'});
    case 401:
      return message == null ? const UnauthorizedException() : UnauthorizedException(message);
    case 403:
      return _isBusinessInactive(body, rawMessage, errors)
          ? const BusinessInactiveException()
          : const UnauthorizedException('Akses ditolak.');
    case 404:
      return message == null ? const NotFoundException() : NotFoundException(message);
    case 409:
      return message == null ? const ConflictException() : ConflictException(message);
    case null || 408 || 429:
      return const NetworkException();
    case 500:
      return const NetworkException('Server sedang bermasalah. Coba lagi nanti.', true);
    case >= 501:
      return const NetworkException('Server sedang bermasalah. Coba lagi nanti.');
    default:
      return UnexpectedException(message ?? 'Terjadi kesalahan tak terduga.', 'status=$statusCode');
  }
}

AppException mapDioException(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
    case DioExceptionType.connectionError:
      return const NetworkException();
    case DioExceptionType.badResponse:
      final mapped = mapHttpFailure(statusCode: e.response?.statusCode, data: e.response?.data);
      if (mapped is UnexpectedException) {
        return UnexpectedException(mapped.message, _redactedDioSummary(e));
      }
      return mapped;
    case DioExceptionType.cancel:
      return UnexpectedException('Permintaan dibatalkan.', _redactedDioSummary(e));
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      return e.error is SocketException
          ? const NetworkException()
          : UnexpectedException('Terjadi kesalahan tak terduga.', _redactedDioSummary(e));
  }
}

/// Jalankan panggilan Dio dan ubah [DioException] menjadi [AppException].
Future<T> guardApi<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on DioException catch (e, stack) {
    Error.throwWithStackTrace(mapDioException(e), stack);
  }
}
