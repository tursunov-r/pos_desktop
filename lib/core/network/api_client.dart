import 'package:dio/dio.dart';

import '../auth/credential_store.dart';

/// Wraps a [Dio] instance with an interceptor that attaches the current
/// access token to every request and, on a 401, refreshes it once (via the
/// cached refresh token) before retrying the original request. If the
/// refresh itself fails, the original 401 is surfaced to the caller — the
/// online screens' repositories treat that as "needs re-login".
class ApiClient {
  ApiClient({required Dio dio, required CredentialStore credentialStore})
      : _dio = dio,
        _credentialStore = credentialStore {
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onError: _onError),
    );
  }

  final Dio _dio;
  final CredentialStore _credentialStore;

  static const _refreshPath = '/admin/auth/refresh';
  static const _retriedAfterRefreshKey = 'retriedAfterRefresh';

  /// Short-lived in-memory access token. Not persisted — set after a
  /// successful [AuthRepository.login] and updated after each refresh.
  String? _accessToken;

  void setAccessToken(String accessToken) => _accessToken = accessToken;

  void _onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_accessToken != null) {
      options.headers['Authorization'] = 'Bearer $_accessToken';
    }
    handler.next(options);
  }

  Future<void> _onError(DioException error, ErrorInterceptorHandler handler) async {
    final requestOptions = error.requestOptions;
    final isUnauthorized = error.response?.statusCode == 401;
    final alreadyRetried = requestOptions.extra[_retriedAfterRefreshKey] == true;
    final isRefreshCall = requestOptions.path == _refreshPath;

    if (!isUnauthorized || alreadyRetried || isRefreshCall) {
      return handler.next(error);
    }

    if (!await _refreshAccessToken()) {
      return handler.next(error);
    }

    requestOptions.extra[_retriedAfterRefreshKey] = true;
    requestOptions.headers['Authorization'] = 'Bearer $_accessToken';
    try {
      handler.resolve(await _dio.fetch(requestOptions));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  /// Exchanges the cached refresh token for a new access/refresh pair.
  /// Refresh tokens rotate on use, so the cache must be updated immediately
  /// or a later refresh would try to reuse an already-invalidated token.
  Future<bool> _refreshAccessToken() async {
    final refreshToken = await _credentialStore.cachedRefreshToken();
    if (refreshToken == null) return false;

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _refreshPath,
        data: {'refresh_token': refreshToken},
      );
      final data = response.data!;
      _accessToken = data['access_token'] as String;
      await _credentialStore.updateRefreshToken(data['refresh_token'] as String);
      return true;
    } on DioException {
      return false;
    }
  }

  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters}) =>
      _dio.get<T>(path, queryParameters: queryParameters);

  Future<Response<T>> post<T>(String path, {dynamic data}) => _dio.post<T>(path, data: data);

  Future<Response<T>> put<T>(String path, {dynamic data}) => _dio.put<T>(path, data: data);

  Future<Response<T>> delete<T>(String path, {dynamic data}) => _dio.delete<T>(path, data: data);
}
