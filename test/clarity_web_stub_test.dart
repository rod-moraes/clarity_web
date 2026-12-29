import 'package:clarity_web/clarity_web.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ClarityWeb non-web stub & public API', () {
    test('ClarityWeb.instance implements ClarityWebAbstract', () {
      expect(ClarityWeb.instance, isA<ClarityWebAbstract>());
    });

    test(
      'setConsent is exposed on non-web stub and throws UnimplementedError',
      () {
        expect(
          () => ClarityWeb.instance.setConsent(analytics: true, ads: false),
          throwsUnimplementedError,
        );
      },
      testOn: 'vm',
    );

    testWidgets('ClarityMask and ClarityUnmask render their children', (
      tester,
    ) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: ClarityMask(
            child: Column(
              children: [
                Text('Sensitive'),
                ClarityUnmask(child: Text('Public')),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Sensitive'), findsOneWidget);
      expect(find.text('Public'), findsOneWidget);
    });
  });
}
