/// Integration test: for each masking scenario, captures TWO golden images:
///
/// - **recording** — the canvas-mirror frame (what Clarity records).
///   Masked regions should be blacked out.
/// - **user** — the raw Flutter canvas (what the user sees).
///   ClarityMask must be invisible; all content should remain visible.
///
/// Run / generate goldens:
///   cd example
///   chromedriver --port=4444 &
///   flutter drive --driver=test_driver/integration_test.dart \
///     --target=integration_test/masking_test.dart \
///     -d web-server --browser-name=chrome
///
/// Update goldens:
///   UPDATE_GOLDENS=true flutter drive ...
@JS()
library;

import 'dart:js_interop';

import 'package:clarity_web/clarity_web.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

// ---------------------------------------------------------------------------
// JS interop
// ---------------------------------------------------------------------------

@JS('window.clarityLib.captureNextFrame')
external JSPromise<JSString> _captureNextFrame();

@JS('eval')
external JSAny? _jsEval(String code);

// ---------------------------------------------------------------------------
// Receipt widget
// ---------------------------------------------------------------------------

Widget _receiptPage({
  bool maskCard = false,
  bool maskAmount = false,
  bool maskAll = false,
  bool unmaskStatus = false,
}) {
  Widget row(String label, String value, {bool mask = false}) {
    final v = Text(value, style: const TextStyle(fontSize: 15));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 15, color: Colors.grey)),
          mask ? ClarityMask(child: v) : v,
        ],
      ),
    );
  }

  Widget statusRow() {
    final w = Text('Completed', style: const TextStyle(fontSize: 15));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('Status',
              style: const TextStyle(fontSize: 15, color: Colors.grey)),
          unmaskStatus ? ClarityUnmask(child: w) : w,
        ],
      ),
    );
  }

  final card = Card(
    elevation: 4,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: Container(
      width: 380,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Purchase Receipt',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const Divider(height: 32),
          row('Date', '2025-03-15'),
          row('Item', 'MacBook Pro 14"'),
          row('Amount', r'$2,499.00', mask: maskAmount),
          row('Card Number', '4532 •••• •••• 7891', mask: maskCard),
          statusRow(),
        ],
      ),
    ),
  );

  final body = maskAll ? ClarityMask(child: card) : card;

  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
        backgroundColor: const Color(0xFFF5F5F5), body: Center(child: body)),
  );
}

// ---------------------------------------------------------------------------
// Capture helpers
// ---------------------------------------------------------------------------

/// Capture the raw Flutter canvas — what the user actually sees.
/// ClarityMask must NOT affect this output.
String _captureUserView() {
  return (_jsEval('''
    (() => {
      const glass = document.querySelector('flt-glass-pane');
      const canvas = glass && glass.shadowRoot && glass.shadowRoot.querySelector('canvas');
      if (!canvas || canvas.width === 0) return '';
      return canvas.toDataURL('image/jpeg', 1.0);
    })()
  ''') as JSString)
      .toDart;
}

/// Activate the canvas mirror, wait for the next frame via a transient
/// one-shot capture promise, and return the masked data-URL.
Future<String> _captureRecordingView(
    WidgetTester tester, ClarityWeb clarity) async {
  final framePromise = _captureNextFrame();
  clarity.setIsCanvasMirrorActive(true);

  String? frame;
  try {
    await tester.runAsync(() async {
      final result = await framePromise.toDart.timeout(
        const Duration(seconds: 10),
      );
      frame = result.toDart;
    });
  } finally {
    clarity.setIsCanvasMirrorActive(false);
  }

  expect(frame, isNotNull,
      reason: 'Canvas mirror did not produce a frame within 10s');
  expect(
    (_jsEval('typeof window.lastClarityFrame === "undefined"') as JSBoolean)
        .toDart,
    isTrue,
    reason: 'Captured frames must not be exposed on window.lastClarityFrame',
  );
  return frame!;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final goldens = <String, dynamic>{};

  late ClarityWeb clarity;

  setUpAll(() async {
    clarity = ClarityWeb.instance;
    await clarity.initClarityWeb(
      'test-project',
      targetFpsMax: 60,
      targetFpsMin: 30,
      quality: 1.0,
    );
  });

  tearDownAll(() {
    binding.reportData = goldens;
  });

  group('Purchase receipt masking', () {
    testWidgets('1. no mask – baseline', (tester) async {
      await tester.pumpWidget(_receiptPage());
      await tester.pumpAndSettle();

      goldens['golden:1_no_mask_user.png'] = _captureUserView();
      goldens['golden:1_no_mask_recording.png'] =
          await _captureRecordingView(tester, clarity);
    });

    testWidgets('2. card number masked', (tester) async {
      await tester.pumpWidget(_receiptPage(maskCard: true));
      await tester.pumpAndSettle();

      goldens['golden:2_card_masked_user.png'] = _captureUserView();
      goldens['golden:2_card_masked_recording.png'] =
          await _captureRecordingView(tester, clarity);
    });

    testWidgets('3. card + amount masked', (tester) async {
      await tester
          .pumpWidget(_receiptPage(maskCard: true, maskAmount: true));
      await tester.pumpAndSettle();

      goldens['golden:3_card_amount_masked_user.png'] = _captureUserView();
      goldens['golden:3_card_amount_masked_recording.png'] =
          await _captureRecordingView(tester, clarity);
    });

    testWidgets('4. entire receipt masked', (tester) async {
      await tester.pumpWidget(_receiptPage(maskAll: true));
      await tester.pumpAndSettle();

      goldens['golden:4_full_mask_user.png'] = _captureUserView();
      goldens['golden:4_full_mask_recording.png'] =
          await _captureRecordingView(tester, clarity);
    });

    testWidgets('5. entire receipt masked + status unmasked', (tester) async {
      await tester
          .pumpWidget(_receiptPage(maskAll: true, unmaskStatus: true));
      await tester.pumpAndSettle();

      goldens['golden:5_unmask_status_user.png'] = _captureUserView();
      goldens['golden:5_unmask_status_recording.png'] =
          await _captureRecordingView(tester, clarity);
    });
  });
}
