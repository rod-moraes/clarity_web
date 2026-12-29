@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:clarity_web/clarity_web.dart';
import 'package:flutter_test/flutter_test.dart';

@JS('eval')
external JSAny? _jsEval(String code);

void _installClaritySpy() {
  _jsEval('''
    (() => {
      window.__clarityCalls = [];
      window.__clarityInitCalls = [];
      window.clarity = function() {
        window.__clarityCalls.push(Array.prototype.slice.call(arguments));
      };
      window.clarityLib = {
        clarityScript: function(projectId) {},
        clarityInit: function(projectId, maxFps, minFps, quality) {
          window.__clarityInitCalls.push({
            projectId: projectId,
            maxFps: maxFps,
            minFps: minFps,
            quality: quality
          });
        }
      };
    })()
  ''');
}

void _clearClarityGlobals() {
  _jsEval('''
    (() => {
      delete window.clarity;
      delete window.clarityLib;
      delete window.__clarityCalls;
      delete window.__clarityInitCalls;
      delete window.isCanvasMirrorActive;
    })()
  ''');
}

int _callCount() => (_jsEval('window.__clarityCalls.length') as JSNumber).toDartInt;

String _callCommand(int index) =>
    (_jsEval('window.__clarityCalls[$index][0]') as JSString).toDart;

bool _isPlainJsObject(String expr) =>
    (_jsEval('''
      (() => {
        const v = $expr;
        return v !== null
          && typeof v === 'object'
          && Object.prototype.toString.call(v) === '[object Object]'
          && Object.getPrototypeOf(v) === Object.prototype;
      })()
    ''') as JSBoolean).toDart;

void main() {
  late ClarityWeb clarity;

  setUp(() {
    clarity = ClarityWeb.instance;
    clarity.resetForTesting();
    _installClaritySpy();
  });

  tearDown(() {
    clarity.resetForTesting();
    _clearClarityGlobals();
  });

  group('ClarityWeb JS interop and consent', () {
    test(
      'initClarityWeb initializes Clarity without granting any automatic consent',
      () async {
        // Intercept appending the clarity_web.js script tag so the test runs
        // offline in Chrome without a network/asset 404, firing load immediately.
        _jsEval('''
          (() => {
            window.__origHeadAppend = document.head.append;
            document.head.append = function(node) {
              if (node && node.tagName === 'SCRIPT' &&
                  typeof node.src === 'string' &&
                  node.src.indexOf('clarity_web.js') !== -1) {
                queueMicrotask(() => node.dispatchEvent(new Event('load')));
                return;
              }
              return window.__origHeadAppend.apply(this, arguments);
            };
          })()
        ''');

        try {
          await clarity.initClarityWeb(
            'proj-123',
            targetFpsMax: 8,
            targetFpsMin: 2,
            quality: 0.25,
          );
        } finally {
          _jsEval('''
            (() => {
              if (window.__origHeadAppend) {
                document.head.append = window.__origHeadAppend;
                delete window.__origHeadAppend;
              }
            })()
          ''');
        }

        expect(clarity.isInitialized, isTrue);
        expect(
          (_jsEval('window.__clarityInitCalls.length') as JSNumber).toDartInt,
          1,
        );
        expect(
          (_jsEval('window.__clarityInitCalls[0].projectId') as JSString).toDart,
          'proj-123',
        );
        // Ensure no consent calls are dispatched automatically on initialization.
        expect(_callCount(), 0);
      },
    );

    test(
      'non-consent API calls never grant consent implicitly during initialization',
      () {
        clarity.setIsCanvasMirrorActive(true);
        clarity.setCustomUserId('user-42');
        clarity.setCustomTag('plan', 'pro');
        clarity.sendCustomEvent('checkout_started');

        expect(clarity.isInitialized, isTrue);
        final commands = List.generate(_callCount(), _callCommand);
        expect(commands, isNot(contains('consent')));
        expect(commands, isNot(contains('consentv2')));
        expect(commands, ['identify', 'set', 'event']);
      },
    );

    test(
      'setConsent passes valid plain JS object to clarity("consentv2", ...) for all states',
      () {
        final cases = <(bool analytics, bool ads, String expectedAnalytics, String expectedAds)>[
          (true, true, 'granted', 'granted'),
          (true, false, 'granted', 'denied'),
          (false, true, 'denied', 'granted'),
          (false, false, 'denied', 'denied'),
        ];

        for (var i = 0; i < cases.length; i++) {
          final (analytics, ads, expectedAnalytics, expectedAds) = cases[i];
          clarity.setConsent(analytics: analytics, ads: ads);

          expect(_callCommand(i), 'consentv2');
          expect(_isPlainJsObject('window.__clarityCalls[$i][1]'), isTrue);
          expect(
            (_jsEval('window.__clarityCalls[$i][1].analytics_Storage') as JSString)
                .toDart,
            expectedAnalytics,
          );
          expect(
            (_jsEval('window.__clarityCalls[$i][1].ad_Storage') as JSString)
                .toDart,
            expectedAds,
          );
          expect(
            (_jsEval('Object.keys(window.__clarityCalls[$i][1]).sort().join(",")')
                    as JSString)
                .toDart,
            'ad_Storage,analytics_Storage',
          );
        }

        // Never calls legacy v1 consent alongside consentv2.
        expect(_callCount(), cases.length);
      },
    );

    test(
      'start(config) converts Dart Map (including nested lists) into a valid plain JS object',
      () {
        clarity.start({
          'projectId': 'proj-abc',
          'delay': 1500,
          'lean': false,
          'track': true,
          'drop': ['utm_source', 'utm_medium'],
          'regions': [
            ['header', '.main-header'],
          ],
        });

        expect(_callCount(), 1);
        expect(_callCommand(0), 'start');
        expect(_isPlainJsObject('window.__clarityCalls[0][1]'), isTrue);
        expect(
          (_jsEval('window.__clarityCalls[0][1].projectId') as JSString).toDart,
          'proj-abc',
        );
        expect(
          (_jsEval('window.__clarityCalls[0][1].delay') as JSNumber).toDartInt,
          1500,
        );
        expect(
          (_jsEval('window.__clarityCalls[0][1].lean') as JSBoolean).toDart,
          isFalse,
        );
        expect(
          (_jsEval('window.__clarityCalls[0][1].track') as JSBoolean).toDart,
          isTrue,
        );
        expect(
          (_jsEval('Array.isArray(window.__clarityCalls[0][1].drop)') as JSBoolean)
              .toDart,
          isTrue,
        );
        expect(
          (_jsEval('window.__clarityCalls[0][1].drop.join(",")') as JSString)
              .toDart,
          'utm_source,utm_medium',
        );
        expect(
          (_jsEval('window.__clarityCalls[0][1].regions[0][1]') as JSString)
              .toDart,
          '.main-header',
        );
      },
    );

    test('setConsent and start safely no-op when Clarity is not loaded', () {
      _clearClarityGlobals();

      expect(clarity.isLoaded, isFalse);
      expect(
        () => clarity.setConsent(analytics: true, ads: false),
        returnsNormally,
      );
      expect(
        () => clarity.start({'projectId': 'proj-abc'}),
        returnsNormally,
      );
      expect(clarity.isInitialized, isFalse);
    });
  });
}
