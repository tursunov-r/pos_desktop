import 'package:dio/dio.dart';

import '../auth/credential_store.dart';
import '../connectivity/connectivity_service.dart';
import '../db/local_store.dart';

/// Wraps a [Dio] instance with an interceptor that attaches the current
/// access token to every request and, on a 401, refreshes it once (via the
/// cached refresh token) before retrying the original request. If the
/// refresh itself fails, the original 401 is surfaced to the caller — the
/// online screens' repositories treat that as "needs re-login".
///
/// Every request's outcome is also reported to [connectivityService]: any
/// response means the server is reachable, a connection error/timeout means
/// it isn't - that's what switches the app between online and offline mode.
class ApiClient {
  ApiClient({
    required Dio dio,
    required CredentialStore credentialStore,
    this.connectivityService,
    this.responseCache,
  })
      : _dio = dio,
        _credentialStore = credentialStore {
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onResponse: _onResponse, onError: _onError),
    );
  }

  final Dio _dio;
  final CredentialStore _credentialStore;
  final ConnectivityService? connectivityService;

  /// Read-through cache of GET responses (see [get]). Null = no caching.
  final LocalStore? responseCache;

  /// Reads that screens may show from the local copy while the server is
  /// unreachable: data the cashier only LOOKS at. Not the cart/orders - those
  /// have their own offline flow and must fail loudly instead.
  static final _cacheableGets = [
    RegExp(r'^/admin/pos/quick-products$'),
    RegExp(r'^/admin/cash-register/'),
    RegExp(r'^/admin/dashboard/'),
    RegExp(r'^/admin/warehouses$'),
    RegExp(r'^/config$'),
  ];

  /// Added to a Map body served from [responseCache]: when it was fetched
  /// (ISO-8601) - screens show "нет связи, данные на ЧЧ:ММ".
  static const offlineCachedAtKey = '_offline_cached_at';

  /// When [data] came from the local copy, the moment it was fetched.
  static DateTime? cachedAt(Object? data) =>
      data is Map && data[offlineCachedAtKey] is String ? DateTime.tryParse(data[offlineCachedAtKey] as String) : null;

  static const _refreshPath = '/admin/auth/refresh';
  static const _retriedAfterRefreshKey = 'retriedAfterRefresh';
  static const _asAdminKey = 'asAdmin';

  static const _connectionFailures = {
    DioExceptionType.connectionError,
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
  };

  /// True if [error] means "the server couldn't be reached" (as opposed to
  /// the server answering with an error).
  static bool isConnectionFailure(Object error) =>
      error is DioException && error.response == null && _connectionFailures.contains(error.type);

  /// Short-lived in-memory access token. Not persisted — set after a
  /// successful [AuthRepository.login] and updated after each refresh.
  String? _accessToken;

  /// Access tokens of OTHER admins on this terminal, obtained on demand by
  /// [requestAs] for replaying their offline-queued actions.
  final Map<int, String> _otherTokens = {};

  void setAccessToken(String accessToken) => _accessToken = accessToken;

  void _onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_accessToken != null && options.extra[_asAdminKey] == null) {
      options.headers['Authorization'] = 'Bearer $_accessToken';
    }
    handler.next(options);
  }

  void _onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    connectivityService?.reportServerReachable(true);
    handler.next(response);
  }

  Future<void> _onError(DioException error, ErrorInterceptorHandler handler) async {
    if (error.response != null) {
      connectivityService?.reportServerReachable(true);
    } else if (_connectionFailures.contains(error.type)) {
      connectivityService?.reportServerReachable(false);
    }

    final requestOptions = error.requestOptions;
    final isUnauthorized = error.response?.statusCode == 401;
    final alreadyRetried = requestOptions.extra[_retriedAfterRefreshKey] == true;
    final isRefreshCall = requestOptions.path == _refreshPath;
    final isOtherAdmin = requestOptions.extra[_asAdminKey] != null;

    if (!isUnauthorized || alreadyRetried || isRefreshCall || isOtherAdmin) {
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

  Future<String?> _refreshFor(int adminId) async {
    final refreshToken = await _credentialStore.refreshTokenFor(adminId);
    if (refreshToken == null) return null;
    final response = await _dio.post<Map<String, dynamic>>(_refreshPath, data: {'refresh_token': refreshToken});
    final data = response.data!;
    await _credentialStore.updateRefreshTokenFor(adminId, data['refresh_token'] as String);
    return _otherTokens[adminId] = data['access_token'] as String;
  }

  /// Sends a request with [adminId]'s own session - used by the sync engine
  /// so an action queued offline by one employee is attributed to them even
  /// if someone else is logged in on the terminal when it syncs. Null or the
  /// active admin = an ordinary request.
  Future<Response<T>> requestAs<T>(
    int? adminId,
    String method,
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final active = await _credentialStore.activeAdminId();
    if (adminId == null || adminId == active) {
      return _dio.request<T>(path, data: data, queryParameters: queryParameters, options: Options(method: method));
    }
    Future<Response<T>> send(String token) => _dio.request<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          options: Options(
            method: method,
            headers: {'Authorization': 'Bearer $token'},
            extra: {_asAdminKey: adminId},
          ),
        );
    final token = _otherTokens[adminId] ?? await _refreshFor(adminId);
    if (token == null) {
      throw StateError('Нет сохранённой сессии сотрудника #$adminId — нужен его вход с интернетом');
    }
    try {
      return await send(token);
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      final fresh = await _refreshFor(adminId);
      if (fresh == null) rethrow;
      return send(fresh);
    }
  }

  /// GET. For the reads in [_cacheableGets] every successful answer is
  /// stored locally (per admin + query) and, if the server can't be reached,
  /// the last stored answer is returned instead of an error - marked with
  /// [offlineCachedAtKey].
  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters}) async {
    final cache = responseCache;
    if (cache == null || !_cacheableGets.any((r) => r.hasMatch(path))) {
      return _dio.get<T>(path, queryParameters: queryParameters);
    }
    final query = queryParameters == null
        ? ''
        : (queryParameters.keys.toList()..sort()).map((k) => '$k=${queryParameters[k]}').join('&');
    final key = 'http.${await _credentialStore.activeAdminId() ?? 0}.$path?$query';
    try {
      final response = await _dio.get<T>(path, queryParameters: queryParameters);
      if (response.data != null) {
        try {
          await cache.write(key, {'at': DateTime.now().toUtc().toIso8601String(), 'data': response.data});
        } catch (_) {}
      }
      return response;
    } on DioException catch (e) {
      if (!isConnectionFailure(e)) rethrow;
      final cached = await cache.readMap(key);
      if (cached == null) rethrow;
      var data = cached['data'];
      if (data is Map) data = <String, dynamic>{...data.cast<String, dynamic>(), offlineCachedAtKey: cached['at']};
      return Response<T>(requestOptions: e.requestOptions, data: data as T, statusCode: 200, extra: {'fromCache': true});
    }
  }

  Future<Response<T>> post<T>(String path, {dynamic data}) => _dio.post<T>(path, data: data);

  Future<Response<T>> put<T>(String path, {dynamic data}) => _dio.put<T>(path, data: data);

  Future<Response<T>> delete<T>(String path, {dynamic data}) => _dio.delete<T>(path, data: data);
}
