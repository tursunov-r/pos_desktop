// Basic smoke test: the app's root widget builds without throwing and shows
// the login screen first (no backend running, no credentials cached).

import 'package:flutter_test/flutter_test.dart';

import 'package:pos_desktop/main.dart';

void main() {
  testWidgets('MyApp shows the login screen on a cold start', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.text('Почта'), findsOneWidget);
    expect(find.text('Пароль'), findsOneWidget);
  });
}
