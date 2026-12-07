import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';

/// Minimal in-memory implementation of [SecureStorageLike] for tests —
/// avoids touching the real flutter_secure_storage platform channel.
class FakeSecureStorage implements SecureStorageLike {
  final Map<String, String> _data = {};

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();
}

/// Test-only cheap Argon2 cost parameters — keeps the suite fast. Production
/// code must use [CredentialStore]'s real defaults instead.
CredentialStore _testStore() =>
    CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8);

void main() {
  test('verifyOffline accepts the correct password and rejects a wrong one', () async {
    final store = _testStore();
    await store.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'rt',
    );
    expect(await store.verifyOffline('correct-password'), true);
    expect(await store.verifyOffline('wrong-password'), false);
  });

  test('clear() wipes credentials so verifyOffline rejects even the correct password afterward', () async {
    final store = _testStore();
    await store.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'rt',
    );
    await store.clear();
    expect(await store.verifyOffline('correct-password'), false);
  });

  test('cachedRefreshToken returns the saved token, and updateRefreshToken rotates it', () async {
    final store = _testStore();
    await store.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'rt-1',
    );
    expect(await store.cachedRefreshToken(), 'rt-1');

    await store.updateRefreshToken('rt-2');
    expect(await store.cachedRefreshToken(), 'rt-2');
  });

  test('cachedPermissions returns the saved permissions, and null after clear', () async {
    final store = _testStore();
    await store.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos', 'refund'],
      refreshToken: 'rt',
    );
    expect(await store.cachedPermissions(), ['pos', 'refund']);
    await store.clear();
    expect(await store.cachedPermissions(), null);
  });
}
