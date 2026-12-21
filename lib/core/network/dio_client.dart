import 'package:dio/dio.dart';
import 'package:stokflow/core/constants/app_config.dart';

/// Membaca token JWT saat ini (dari secure storage). `null` = belum login.
typedef TokenReader = Future<String?> Function();

/// Menyisipkan `Authorization: Bearer <jwt>`. Server mengambil `business_id` dari token,
/// jadi klien tidak pernah mengirim `business_id` di body.
/// Endpoint publik (`/auth/login`, `/auth/register`) tidak pernah dikirimkan header `Authorization`.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._readToken);

  static const List<String> _publicAuthPaths = ['/auth/login', '/auth/register'];

  final TokenReader _readToken;

  bool _isPublicAuthPath(String path) {
    final normalized = path.startsWith('/') ? path : '/$path';
    for (final prefix in _publicAuthPaths) {
      if (normalized == prefix || normalized.startsWith('$prefix/') || normalized.startsWith('$prefix?')) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (_isPublicAuthPath(options.path)) {
      options.headers.remove('Authorization');
      handler.next(options);
      return;
    }
    final token = await _readToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }
}

/// Dio untuk Stockflow API. Path pada request diawali `/` (mis. `/auth/login`).
/// Ubah error lewat `guardApi` di `api_error_mapper.dart`, bukan di interceptor.
Dio createDio({required AppConfig config, required TokenReader readToken, HttpClientAdapter? adapter}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiBaseUrl,
      connectTimeout: config.requestTimeout,
      sendTimeout: config.requestTimeout,
      receiveTimeout: config.requestTimeout,
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
      headers: {'Accept': 'application/json'},
    ),
  )..interceptors.add(AuthInterceptor(readToken));
  if (adapter != null) dio.httpClientAdapter = adapter;
  return dio;
}
