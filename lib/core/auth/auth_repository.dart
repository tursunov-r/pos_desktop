import 'package:dio/dio.dart';

import 'credential_store.dart';

/// Outcome of a login attempt, whether resolved online or from the local
/// offline credential cache.
class LoginResult {
  const LoginResult({
    required this.success,
    this.permissions,
    this.offline = false,
    this.accessToken,
    this.adminId,
    this.name,
    this.image,
    this.warehouseIds,
    this.error,
  });

  final bool success;

  /// Human-readable reason for a failure, when it's not just "wrong PIN /
  /// password" (e.g. offline and no cached credentials for this admin).
  final String? error;

  /// Warehouses this admin is pinned to (`admin.warehouse_ids`); empty means
  /// unrestricted. Null on the offline-fallback path. Drives the shift-start
  /// warehouse picker the same way the web admin's POS page does.
  final List<int>? warehouseIds;
  final List<String>? permissions;

  /// True when this result came from the offline fallback rather than a
  /// live call to the backend.
  final bool offline;

  /// The fresh access token from the online login response. Null for the
  /// offline-fallback path, which never reached the server and so has no
  /// fresh token to hand back.
  final String? accessToken;

  /// Identity fields from the online response, used to remember this admin
  /// in the startup account picker. Null for the offline-fallback path.
  final int? adminId;
  final String? name;
  final String? image;
}

/// Logs an admin in against the backend, falling back to a locally-cached,
/// Argon2-hashed credential when the device has no connectivity.
class AuthRepository {
  AuthRepository({required Dio dio, CredentialStore? credentialStore})
      : _dio = dio,
        _credentialStore = credentialStore ?? CredentialStore();

  final Dio _dio;
  final CredentialStore _credentialStore;

  static const _connectivityFailureTypes = {
    DioExceptionType.connectionError,
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
  };

  Future<LoginResult> login(String email, String password) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/admin/auth/login',
        data: {'email': email, 'password': password},
      );
      final data = response.data!;
      final admin = data['admin'] as Map<String, dynamic>;
      final permissions = (admin['permissions'] as List).cast<String>();

      await _credentialStore.saveAfterOnlineLogin(
        adminId: admin['id'] as int,
        password: password,
        permissions: permissions,
        refreshToken: data['refresh_token'] as String,
        name: admin['name'] as String?,
        warehouseIds: _warehouseIds(admin),
      );

      return LoginResult(
        success: true,
        permissions: permissions,
        accessToken: data['access_token'] as String,
        adminId: admin['id'] as int,
        name: admin['name'] as String?,
        image: admin['image'] as String?,
        warehouseIds: _warehouseIds(admin),
      );
    } on DioException catch (error) {
      if (!_connectivityFailureTypes.contains(error.type)) {
        // A real response came back (e.g. 401 wrong credentials) — do not
        // mask that with the offline fallback.
        return const LoginResult(success: false);
      }

      final isValid = await _credentialStore.verifyOffline(password);
      if (!isValid) {
        return const LoginResult(success: false, offline: true);
      }
      final permissions = await _credentialStore.cachedPermissions();
      final adminId = await _credentialStore.activeAdminId();
      final profile = adminId == null ? null : await _credentialStore.adminProfile(adminId);
      return LoginResult(
        success: true,
        permissions: permissions,
        offline: true,
        adminId: adminId,
        name: profile?.name,
        warehouseIds: profile?.warehouseIds,
      );
    }
  }

  /// Re-authenticates a different admin on this shared terminal without
  /// touching whoever was previously logged in - no prior session is
  /// revoked, matching the "several admins active at once, switch by PIN"
  /// requirement.
  ///
  /// Offline fallback: if the server can't be reached, the PIN is checked
  /// against the hash saved at this admin's last online PIN login on this
  /// terminal, and their cached session is re-activated - the terminal keeps
  /// selling, and the API client refreshes with their token once the server
  /// is back.
  Future<LoginResult> pinLogin(int adminId, String pin) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/admin/auth/pin-login',
        data: {'admin_id': adminId, 'pin': pin},
      );
      final data = response.data!;
      final admin = data['admin'] as Map<String, dynamic>;
      final permissions = (admin['permissions'] as List).cast<String>();

      await _credentialStore.saveAfterPinLogin(
        adminId: admin['id'] as int,
        permissions: permissions,
        refreshToken: data['refresh_token'] as String,
        pin: pin,
        name: admin['name'] as String?,
        warehouseIds: _warehouseIds(admin),
      );

      return LoginResult(
        success: true,
        permissions: permissions,
        accessToken: data['access_token'] as String,
        adminId: admin['id'] as int,
        name: admin['name'] as String?,
        image: admin['image'] as String?,
        warehouseIds: _warehouseIds(admin),
      );
    } on DioException catch (error) {
      if (!_connectivityFailureTypes.contains(error.type)) return const LoginResult(success: false);
      return _offlinePinLogin(adminId, pin);
    }
  }

  Future<LoginResult> _offlinePinLogin(int adminId, String pin) async {
    if (!await _credentialStore.hasOfflinePin(adminId)) {
      return const LoginResult(
        success: false,
        offline: true,
        error: 'Нет связи с сервером. Офлайн-вход по PIN станет доступен после первого входа этого сотрудника с интернетом.',
      );
    }
    if (!await _credentialStore.verifyPinOffline(adminId, pin)) {
      return const LoginResult(success: false, offline: true);
    }
    await _credentialStore.activateCachedSession(adminId);
    final profile = await _credentialStore.adminProfile(adminId);
    return LoginResult(
      success: true,
      offline: true,
      adminId: adminId,
      name: profile?.name,
      permissions: profile?.permissions ?? const [],
      warehouseIds: profile?.warehouseIds ?? const [],
    );
  }

  Future<void> logout() async {
    try {
      await _dio.post('/admin/auth/logout');
    } on DioException {
      // Best-effort: logging out of the backend session can't happen
      // offline, but the local credential cache must still be wiped.
    }
    await _credentialStore.clear();
  }

  static List<int> _warehouseIds(Map<String, dynamic> admin) =>
      ((admin['warehouse_ids'] as List?) ?? const []).map((id) => (id as num).toInt()).toList();
}
