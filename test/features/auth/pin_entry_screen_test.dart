import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/account_directory.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';

import 'package:pos_desktop/features/auth/pin_entry_screen.dart';

class _MemoryStorage implements SecureStorageLike {
  final _data = <String, String>{};
  @override
  Future<void> write({required String key, required String? value}) async =>
      value == null ? _data.remove(key) : _data[key] = value;
  @override
  Future<String?> read({required String key}) async => _data[key];
  @override
  Future<void> delete({required String key}) async => _data.remove(key);
  @override
  Future<void> deleteAll() async => _data.clear();
}

class _FakeAuth extends AuthRepository {
  _FakeAuth()
      : super(
          dio: Dio(),
          credentialStore: CredentialStore(secureStorage: _MemoryStorage(), iterations: 1, memoryPowerOf2: 8),
        );

  final pins = <String>[];

  @override
  Future<LoginResult> pinLogin(int adminId, String pin) async {
    pins.add(pin);
    return LoginResult(success: pin == '1234');
  }
}

Future<(_FakeAuth, List<LoginResult>, List<int>)> _pump(WidgetTester tester) async {
  final auth = _FakeAuth();
  final successes = <LoginResult>[];
  final backs = <int>[];
  await tester.pumpWidget(MaterialApp(
    home: PinEntryScreen(
      account: const CachedAccount(adminId: 7, name: 'Анна'),
      authRepository: auth,
      onLoginSuccess: successes.add,
      onUseEmailInstead: () {},
      onBack: () => backs.add(1),
    ),
  ));
  await tester.pumpAndSettle();
  return (auth, successes, backs);
}

void main() {
  testWidgets('PIN can be typed on the keyboard and submits itself after 4 digits', (tester) async {
    final (auth, successes, _) = await _pump(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad2);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    expect(auth.pins, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
    await tester.pump(); // spinner keeps animating after success - no settle

    expect(auth.pins, ['1234']);
    expect(successes, hasLength(1));
  });

  testWidgets('a wrong PIN clears the pad and both keyboard and on-screen keys keep working', (tester) async {
    final (auth, successes, backs) = await _pump(tester);

    for (final k in [LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit5]) {
      await tester.sendKeyEvent(k);
    }
    await tester.pumpAndSettle();
    expect(auth.pins, ['5555']);
    expect(successes, isEmpty);
    expect(find.text('Неверный PIN'), findsOneWidget);

    // Keyboard still works after an error, and the on-screen pad too.
    await tester.tap(find.widgetWithText(OutlinedButton, '1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump();
    expect(auth.pins, ['5555', '1234']);

    expect(successes, hasLength(1));
  });

  testWidgets('Esc returns to the account list', (tester) async {
    final (_, _, backs) = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(backs, hasLength(1));
  });
}
