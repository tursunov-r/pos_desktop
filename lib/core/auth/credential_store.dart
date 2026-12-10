import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:argon2/argon2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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

  static const _adminIdKey = 'pos_desktop.credential.admin_id';
  static const _passwordHashKey = 'pos_desktop.credential.password_hash';
  static const _saltKey = 'pos_desktop.credential.salt';
  static const _permissionsKey = 'pos_desktop.credential.permissions';
  static const _refreshTokenKey = 'pos_desktop.credential.refresh_token';

  Future<void> saveAfterOnlineLogin({
    required int adminId,
    required String password,
    required List<String> permissions,
    required String refreshToken,
  }) async {
    final salt = _generateSalt();
    final hash = _hash(password, salt);

    await _storage.write(key: _adminIdKey, value: adminId.toString());
    await _storage.write(key: _passwordHashKey, value: _toHex(hash));
    await _storage.write(key: _saltKey, value: _toHex(salt));
    await _storage.write(key: _permissionsKey, value: jsonEncode(permissions));
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
  }

  /// Switches the active session to an admin who logged in via PIN rather
  /// than password - there's no plaintext password to hash for the offline
  /// fallback, so the old admin's offline-login fields are cleared instead
  /// of left stale (verifyOffline must never match the wrong admin).
  Future<void> saveAfterPinLogin({
    required int adminId,
    required List<String> permissions,
    required String refreshToken,
  }) async {
    await _storage.write(key: _adminIdKey, value: adminId.toString());
    await _storage.delete(key: _passwordHashKey);
    await _storage.delete(key: _saltKey);
    await _storage.write(key: _permissionsKey, value: jsonEncode(permissions));
    await _storage.write(key: _refreshTokenKey, value: refreshToken);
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
  Future<void> updateRefreshToken(String refreshToken) =>
      _storage.write(key: _refreshTokenKey, value: refreshToken);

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
