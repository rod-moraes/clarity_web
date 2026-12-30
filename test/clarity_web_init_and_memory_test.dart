@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:clarity_web/clarity_web.dart';
import 'package:flutter_test/flutter_test.dart';

@JS('eval')
external JSAny? _jsEval(String code);

const _clarityScriptPath = 'assets/packages/clarity_web/web/js/clarity_web.js';

void _setNavigatorOnline(bool isOnline) {
  _jsEval('''
    (() => {
      Object.defineProperty(navigator, 'onLine', {
        configurable: true,
        get: () => ${isOnline ? 'true' : 'false'}
      });
    })()
  ''');
}

void _restoreNavigatorOnline() {
  _jsEval('''
    (() => {
      try {
        delete navigator.onLine;
      } catch (_) {}
      Object.defineProperty(navigator, 'onLine', {
        configurable: true,
        get: () => true
      });
    })()
  ''');
}

void _interceptScriptAppend(String mode) {
  // Supported modes:
  // - 'load_with_lib': defines mock clarityLib + clarity and fires load
  // - 'load_without_lib': fires load without defining window.clarityLib
  // - 'error': fires error (simulating 404 / CSP / adblocker block)
  // - 'hang': never fires load or error (simulating stalled / silently blocked script)
  _jsEval('''
    (() => {
      window.__scriptAppendCount = 0;
      if (!window.__origHeadAppend) {
        window.__origHeadAppend = document.head.append;
      }
      document.head.append = function(node) {
        if (node && node.tagName === 'SCRIPT' &&
            typeof node.src === 'string' &&
            node.src.indexOf('$_clarityScriptPath') !== -1) {
          window.__scriptAppendCount++;
          // Prevent Chrome from issuing a real network request while keeping the
          // element mounted with its exact src attribute for DOM cleanup assertions.
          node.type = 'application/x-clarity-test';
          window.__origHeadAppend.call(this, node);
          if ('$mode' === 'load_with_lib') {
            queueMicrotask(() => {
              window.clarity = function() {};
              window.clarityLib = {
                clarityScript: function() {},
                clarityInit: function(projectId, maxFps, minFps, quality) {
                  window.__lastInitArgs = { projectId, maxFps, minFps, quality };
                }
              };
              node.dispatchEvent(new Event('load'));
            });
          } else if ('$mode' === 'load_without_lib') {
            queueMicrotask(() => {
              node.dispatchEvent(new Event('load'));
            });
          } else if ('$mode' === 'error') {
            queueMicrotask(() => {
              node.dispatchEvent(new Event('error'));
            });
          }
          // 'hang' intentionally dispatches neither load nor error.
          return;
        }
        return window.__origHeadAppend.apply(this, arguments);
      };
    })()
  ''');
}

void _restoreScriptAppend() {
  _jsEval('''
    (() => {
      if (window.__origHeadAppend) {
        document.head.append = window.__origHeadAppend;
        delete window.__origHeadAppend;
      }
      delete window.__scriptAppendCount;
      delete window.__lastInitArgs;
    })()
  ''');
}

void _cleanupDomAndGlobals() {
  _jsEval('''
    (() => {
      document.querySelectorAll('script[src*="$_clarityScriptPath"]').forEach((el) => el.remove());
      document.querySelectorAll('script[src*="clarity.ms/tag/"]').forEach((el) => el.remove());
      delete window.clarity;
      delete window.clarityLib;
      delete window.isCanvasMirrorActive;
      delete window.lastClarityFrame;
    })()
  ''');
}

int _injectedScriptCount() =>
    (_jsEval('document.querySelectorAll(\'script[src*="$_clarityScriptPath"]\').length')
            as JSNumber)
        .toDartInt;

void main() {
  late ClarityWeb clarity;

  setUp(() {
    clarity = ClarityWeb.instance;
    clarity.resetForTesting();
    _cleanupDomAndGlobals();
    _restoreNavigatorOnline();
  });

  tearDown(() {
    _restoreScriptAppend();
    _restoreNavigatorOnline();
    clarity.resetForTesting();
    _cleanupDomAndGlobals();
  });

  group('ClarityWeb initialization reliability', () {
    test('fails fast with offline reason when browser is offline', () async {
      _setNavigatorOnline(false);

      await expectLater(
        clarity.initClarityWeb('proj-offline'),
        throwsA(
          isA<ClarityInitializationException>().having(
            (e) => e.reason,
            'reason',
            ClarityInitFailureReason.offline,
          ),
        ),
      );

      expect(clarity.isInitialized, isFalse);
      expect(_injectedScriptCount(), 0);
    });

    test(
      'fails gracefully and removes script element when script loading errors',
      () async {
        _interceptScriptAppend('error');

        await expectLater(
          clarity.initClarityWeb('proj-error'),
          throwsA(
            isA<ClarityInitializationException>().having(
              (e) => e.reason,
              'reason',
              ClarityInitFailureReason.loadError,
            ),
          ),
        );

        expect(clarity.isInitialized, isFalse);
        expect(_injectedScriptCount(), 0);
      },
    );

    test(
      'times out gracefully and cleans up script element when load hangs',
      () async {
        _interceptScriptAppend('hang');

        await expectLater(
          clarity.initClarityWeb(
            'proj-timeout',
            timeout: const Duration(milliseconds: 50),
          ),
          throwsA(
            isA<ClarityInitializationException>()
                .having((e) => e.reason, 'reason', ClarityInitFailureReason.timeout)
                .having((e) => e.cause, 'cause', isA<TimeoutException>()),
          ),
        );

        expect(clarity.isInitialized, isFalse);
        expect(_injectedScriptCount(), 0);
      },
    );

    test(
      'fails gracefully when script loads without exposing window.clarityLib',
      () async {
        _interceptScriptAppend('load_without_lib');

        await expectLater(
          clarity.initClarityWeb('proj-blocked'),
          throwsA(
            isA<ClarityInitializationException>().having(
              (e) => e.reason,
              'reason',
              ClarityInitFailureReason.unavailable,
            ),
          ),
        );

        expect(clarity.isInitialized, isFalse);
        expect(_injectedScriptCount(), 0);
      },
    );

    test(
      'allows retrying initialization after a previous failure',
      () async {
        _interceptScriptAppend('error');
        await expectLater(
          clarity.initClarityWeb('proj-retry'),
          throwsA(isA<ClarityInitializationException>()),
        );
        expect(clarity.isInitialized, isFalse);

        _interceptScriptAppend('load_with_lib');
        await clarity.initClarityWeb('proj-retry');

        expect(clarity.isInitialized, isTrue);
        expect(
          (_jsEval('window.__lastInitArgs.projectId') as JSString).toDart,
          'proj-retry',
        );
      },
    );

    test(
      'deduplicates concurrent initClarityWeb calls into a single script load',
      () async {
        _interceptScriptAppend('load_with_lib');

        await Future.wait([
          clarity.initClarityWeb('proj-concurrent'),
          clarity.initClarityWeb('proj-concurrent'),
        ]);

        expect(clarity.isInitialized, isTrue);
        expect(
          (_jsEval('window.__scriptAppendCount') as JSNumber).toDartInt,
          1,
        );
      },
    );
  });
}
