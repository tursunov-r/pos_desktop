import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/features/nav/nav_shell.dart';

/// `performLogout` is tested directly with a plain `test()`, not
/// `testWidgets()` — pumping `NavShell` subscribes `NeedsAttentionBanner` to
/// a real drift `.watch()` stream via `SyncEngine`, which hangs this
/// project's `flutter test` at teardown regardless of pump strategy or
/// unmount-before-close ordering (a sqlite3-FFI/`testWidgets` interaction,
/// reproduced with zero plan-specific code involved — see the comment on
/// `performLogout` in `nav_shell.dart`). Testing the extracted logic
/// directly proves the same behavior without touching that hang.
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

/// Hand-written fake that tracks whether logout() was actually called,
/// without reaching the network — real AuthRepository.logout() always POSTs
/// to the backend first, which has nothing to talk to in this test.
class FakeAuthRepository extends AuthRepository {
  FakeAuthRepository()
      : super(
          dio: Dio(),
          credentialStore: CredentialStore(
            secureStorage: FakeSecureStorage(),
            iterations: 1,
            memoryPowerOf2: 8,
          ),
        );

  int logoutCallCount = 0;

  @override
  Future<void> logout() async {
    logoutCallCount++;
  }
}

void main() {
  test('performLogout calls AuthRepository.logout() and invokes onLoggedOut', () async {
    final authRepository = FakeAuthRepository();
    var loggedOutCallCount = 0;

    await performLogout(authRepository, () => loggedOutCallCount++);

    expect(authRepository.logoutCallCount, 1);
    expect(loggedOutCallCount, 1);
  });
}
