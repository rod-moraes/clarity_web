import 'dart:io';

import 'package:clarity_web/clarity_web.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ClarityInitializationException and non-web stub', () {
    test('ClarityInitializationException formats reason and message', () {
      const error = ClarityInitializationException(
        'Browser is offline.',
        reason: ClarityInitFailureReason.offline,
      );

      expect(error.reason, ClarityInitFailureReason.offline);
      expect(error.message, 'Browser is offline.');
      expect(error.cause, isNull);
      expect(
        error.toString(),
        'ClarityInitializationException(offline): Browser is offline.',
      );
    });

    test(
      'non-web initClarityWeb accepts optional timeout parameter',
      () {
        expect(
          () => ClarityWeb.instance.initClarityWeb(
            'test-project',
            timeout: const Duration(seconds: 3),
          ),
          throwsUnimplementedError,
        );
      },
      testOn: 'vm',
    );
  });

  group('clarity_web.js memory and script-load safeguards', () {
    test(
      'does not expose window.lastClarityFrame and releases frame buffers',
      () {
        final jsSource = File('web/js/clarity_web.js').readAsStringSync();

        expect(jsSource, isNot(contains('lastClarityFrame')));
        expect(jsSource, contains("overlay.removeAttribute('src')"));
        expect(jsSource, contains('clearMaskBuffers'));
        expect(jsSource, contains('captureNextFrame'));
        expect(jsSource, contains('t.onerror'));
        expect(jsSource, contains('navigator.onLine === false'));
      },
      testOn: 'vm',
    );
  });
}
