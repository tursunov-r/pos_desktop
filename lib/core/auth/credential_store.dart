import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:argon2/argon2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/app_config.dart';

/// The subset of [FlutterSecureStorage]'s API that [CredentialStore] needs.
///
/// Defined separately so tests can inject an in-memory fake instead of the
/// real platform-channel-backed storage.
abstract class SecureStorageLike {
  Future<void> write({required String key, required String? value});
  Future<String?> read({required String key});
  Future<void> delete({required String key});
  Future<void> deleteAll();
}

/// The real [FlutterSecureStorage]-backed [SecureStorageLike] — exported
/// (not file-private) so other device-local-settings stores (e.g.
/// `ReceiptPrinterService`) can reuse the same default without duplicating
/// this adapter.
class FlutterSecureStorageAdapter implements SecureStorageLike {
  FlutterSecureStorageAdapter(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<void> write({required String key, required String? value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// Last known identity of an admin who has logged in on this terminal.
class CachedAdminProfile {
  const CachedAdminProfile({
    required this.adminId,
    required this.name,
    required this.permissions,
    required this.warehouseIds,
  });

  final int adminId;
  final String? name;
  final List<String> permissions;
  final List<int> warehouseIds;
}

/// Stores the admin's identity and a locally-derived password hash so login
/// can be verified offline, without ever persisting the plaintext password
/// or the server's own password hash.
class CredentialStore {
  /// [iterations] / [memoryPowerOf2] default to the `argon2` package's own
  /// recommended cost parameters. Tests may override them with cheaper
  /// values for speed — production code must not.
  CredentialStore({
    SecureStorageLike? secureStorage,
    this.iterations = Argon2Parameters.DEFAULT_ITERATIONS,
    this.memoryPowerOf2 = Argon2Parameters.DEFAULT_MEMORY_COST,
  }) : _storage =
            secureStorage ?? FlutterSecureStorageAdapter(FlutterSecureStorage());

  final SecureStorageLike _storage;
  final int iterations;
  final int memoryPowerOf2;

  static const _adminIdKey = '$storagePrefix.credential.admin_id';
  static const _passwordHashKey = '$storagePrefix.credential.password_hash';
  static const _saltKey = '$storagePrefix.credential.salt';
  static const _permissionsKey = '$storagePrefix.credential.permissions';
  static const _refreshTokenKey = '$storagePrefix.credential.refresh_token';

  // Per-admin entries: several employees share one terminal, and each one's
  // offline-queued sales/shift events must later be replayed with THEIR own
  // session - so every admin keeps their own refresh token, profile (for an
  // offline login) and PIN hash (for an offline PIN login).
  static String _adminRefreshTokenKey(int adminId) => '$storagePrefix.admin.$adminId.refresh_token';
  static String _adminProfileKey(int adminId) => '$storagePrefix.admin.$adminId.profile';
  static String _adminPinKey(int adminId) => '$storagePrefix.admin.$adminId.pin';

  Future<void> saveAfterOnlineLogin({
    required int adminId,
    required String password,
    required List<String> permissions,
    required String refreshToken,
    String? name,
    List<int>? warehouseIds,
  }) async {
    final salt = _generateSalt();
    final hash = _hash(password, salt);

    await _storage.write(key: _adminIdKey, value: adminId.toString());
    await _storage.write(key: _passwordHashKey, value: _toHex(hash));
    await _storage.write(key: _saltKey, value: _toHex(salt));
    await _storage.write(key: _permissionsKey, value: jsonEncode(permissions));
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
    await _saveAdmin(adminId, refreshToken, permissions, name, warehouseIds);
  }

  /// Switches the active session to an admin who logged in via PIN rather
  /// than password - there's no plaintext password to hash for the offline
  /// fallback, so the old admin's offline-login fields are cleared instead
  /// of left stale (verifyOffline must never match the wrong admin).
  Future<void> saveAfterPinLogin({
    required int adminId,
    required List<String> permissions,
    required String refreshToken,
    String? pin,
    String? name,
    List<int>? warehouseIds,
  }) async {
    await _storage.write(key: _adminIdKey, value: adminId.toString());
    await _storage.delete(key: _passwordHashKey);
    await _storage.delete(key: _saltKey);
    await _storage.write(key: _permissionsKey, value: jsonEncode(permissions));
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
    await _saveAdmin(adminId, refreshToken, permissions, name, warehouseIds);
    if (pin != null) {
      final salt = _generateSalt();
      await _storage.write(
        key: _adminPinKey(adminId),
        value: jsonEncode({'hash': _toHex(_hash(pin, salt)), 'salt': _toHex(salt)}),
      );
    }
  }

  Future<void> _saveAdmin(
    int adminId,
    String refreshToken,
    List<String> permissions,
    String? name,
    List<int>? warehouseIds,
  ) async {
    await _storage.write(key: _adminRefreshTokenKey(adminId), value: refreshToken);
    await _storage.write(
      key: _adminProfileKey(adminId),
      value: jsonEncode({'permissions': permissions, 'name': name, 'warehouse_ids': warehouseIds ?? const <int>[]}),
    );
  }

  /// What an offline login hands back: the admin's last known profile.
  Future<CachedAdminProfile?> adminProfile(int adminId) async {
    final raw = await _storage.read(key: _adminProfileKey(adminId));
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return CachedAdminProfile(
      adminId: adminId,
      name: json['name'] as String?,
      permissions: (json['permissions'] as List? ?? const []).cast<String>(),
      warehouseIds: (json['warehouse_ids'] as List? ?? const []).map((e) => (e as num).toInt()).toList(),
    );
  }

  /// True if [pin] matches the PIN this admin last logged in with online on
  /// this terminal. False if it doesn't, or if they never did.
  Future<bool> verifyPinOffline(int adminId, String pin) async {
    final raw = await _storage.read(key: _adminPinKey(adminId));
    if (raw == null) return false;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return _toHex(_hash(pin, _fromHex(json['salt'] as String))) == json['hash'];
  }

  Future<bool> hasOfflinePin(int adminId) async => await _storage.read(key: _adminPinKey(adminId)) != null;

  /// Makes [adminId] the terminal's active session again without a server
  /// round-trip (offline login): the API client will refresh with THEIR
  /// refresh token as soon as the server is back.
  Future<void> activateCachedSession(int adminId) async {
    final profile = await adminProfile(adminId);
    await _storage.write(key: _adminIdKey, value: adminId.toString());
    final token = await _storage.read(key: _adminRefreshTokenKey(adminId));
    if (token != null) await _storage.write(key: _refreshTokenKey, value: token);
    if (profile != null) await _storage.write(key: _permissionsKey, value: jsonEncode(profile.permissions));
  }

  Future<int?> activeAdminId() async => int.tryParse(await _storage.read(key: _adminIdKey) ?? '');

  Future<String?> refreshTokenFor(int adminId) => _storage.read(key: _adminRefreshTokenKey(adminId));

  Future<void> updateRefreshTokenFor(int adminId, String refreshToken) async {
    await _storage.write(key: _adminRefreshTokenKey(adminId), value: refreshToken);
    if (await activeAdminId() == adminId) await _storage.write(key: _refreshTokenKey, value: refreshToken);
  }

  Future<bool> verifyOffline(String password) async {
    final storedHashHex = await _storage.read(key: _passwordHashKey);
    final storedSaltHex = await _storage.read(key: _saltKey);
    if (storedHashHex == null || storedSaltHex == null) {
      return false;
    }

    final candidateHash = _hash(password, _fromHex(storedSaltHex));
    return _toHex(candidateHash) == storedHashHex;
  }

  Future<String?> cachedRefreshToken() => _storage.read(key: _refreshTokenKey);

  /// Rotates the cached refresh token in isolation, without a full
  /// re-login — used after the API client exchanges a refresh token for a
  /// new access/refresh pair (this project's refresh tokens are
  /// rotate-on-use, so the old one must be replaced immediately).
  Future<void> updateRefreshToken(String refreshToken) async {
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
    final adminId = await activeAdminId();
    if (adminId != null) await _storage.write(key: _adminRefreshTokenKey(adminId), value: refreshToken);
  }

  Future<List<String>?> cachedPermissions() async {
    final raw = await _storage.read(key: _permissionsKey);
    if (raw == null) return null;
    return (jsonDecode(raw) as List).cast<String>();
  }

  Future<void> clear() => _storage.deleteAll();

  Uint8List _generateSalt() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  }

  Uint8List _hash(String password, Uint8List salt) {
    final parameters = Argon2Parameters(
      Argon2Parameters.ARGON2_i,
      salt,
      iterations: iterations,
      memoryPowerOf2: memoryPowerOf2,
    );
    final generator = Argon2BytesGenerator()..init(parameters);
    final passwordBytes = parameters.converter.convert(password);
    final result = Uint8List(32);
    generator.generateBytes(passwordBytes, result, 0, result.length);
    return result;
  }

  String _toHex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  Uint8List _fromHex(String hex) => Uint8List.fromList([
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ]);
}
