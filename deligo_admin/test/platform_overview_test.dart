import 'package:deligo_admin/platform_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'partner earnings use explicit server test totals and never claim real balance',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DeligoPlatformOverview(
                language: 2,
                finance: true,
                loader: (_) async => {
                  'allowed': true,
                  'test_only': true,
                  'totals': {
                    'gross': 600,
                    'commission': 60,
                    'net': 540,
                    'n': 1,
                  },
                  'daily': [
                    {'day': '2026-12-29', 'net': 540},
                  ],
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('540 DA'), findsNWidgets(2));
      expect(
        find.text(
          'Completed test deliveries only. Not a withdrawable balance.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('privileged dashboard fails closed on denial', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DeligoPlatformOverview(
              language: 2,
              admin: true,
              loader: (_) async => {
                'allowed': false,
                'test_only': true,
                'restaurants': {'approved': 999},
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('999'), findsNothing);
    expect(
      find.text('Data unavailable. Check connectivity or Step 46 update.'),
      findsOneWidget,
    );
  });
}
