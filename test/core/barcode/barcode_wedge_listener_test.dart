import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/barcode/barcode_wedge_listener.dart';

void main() {
  test('rapid keystrokes followed by Enter emit exactly one code', () {
    fakeAsync((async) {
      final codes = <String>[];
      final listener = BarcodeWedgeListener(onCode: codes.add);

      for (final char in '123456'.split('')) {
        listener.onKey(char);
        async.elapse(const Duration(milliseconds: 5));
      }
      listener.onEnter();
      async.flushTimers();

      expect(codes, ['123456']);
    });
  });

  test(
    'slow human-paced keystrokes followed by Enter also emit one code (Enter always terminates)',
    () {
      fakeAsync((async) {
        final codes = <String>[];
        final listener = BarcodeWedgeListener(onCode: codes.add);

        for (final char in 'abcdef'.split('')) {
          listener.onKey(char);
          // A real human pausing between keystrokes — well over any
          // plausible scan-speed gate, and over the old 50ms default.
          async.elapse(const Duration(milliseconds: 250));
        }
        listener.onEnter();
        async.flushTimers();

        expect(codes, ['abcdef']);
      });
    },
  );

  test(
    'rapid keystrokes with no Enter, followed by a long pause, do not emit',
    () {
      fakeAsync((async) {
        final codes = <String>[];
        final listener = BarcodeWedgeListener(onCode: codes.add);

        for (final char in '999888'.split('')) {
          listener.onKey(char);
          async.elapse(const Duration(milliseconds: 5));
        }
        // No Enter — long pause exceeds the inter-keystroke timeout.
        async.elapse(const Duration(seconds: 5));
        async.flushTimers();

        expect(codes, isEmpty);
      });
    },
  );
}
