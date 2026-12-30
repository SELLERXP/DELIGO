import 'package:deligo_rider/ride_history.dart';
import 'package:deligo_rider/ride_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RiderHistoryItem ride(String status) => RiderHistoryItem.fromJson({
  'id': 'test-ride', 'distance_m': 15500, 'duration_s': 960, 'fare_dzd': 721,
  'currency': 'DZD', 'created_at': '2026-12-20T10:00:00Z', 'dispatch_status': status,
  'closed_by': 'rider', 'close_reason': 'change_of_plan',
});

void main() {
  test('terminal stages cannot be closed again', () {
    for (final status in ['test_completed', 'test_cancelled', 'test_ended_early']) {
      expect(ride(status).status.canClose, isFalse);
    }
    expect(ride('test_requested').status.canClose, isTrue);
    expect(ride('test_in_progress').status.canClose, isTrue);
  });

  testWidgets('cancel requires confirmation and reason, then updates history', (tester) async {
    var status = 'test_requested';
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: RideHistoryPanel(language: 0, loadHistory: () async => [ride(status)],
        closeRide: (id, reason, early) async {
          expect(id, 'test-ride');
          expect(reason, 'change_of_plan');
          expect(early, isFalse);
          calls++;
          status = 'test_cancelled';
          return status;
        }),
    ))));
    await tester.pumpAndSettle();
    final cancel = find.byKey(const ValueKey('cancel-test-ride'));
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(AlertDialog), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'تأكيد');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.ensureVisible(find.text('تغيير الخطة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تغيير الخطة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('cancel-test-ride')), findsNothing);
    final summary = find.byKey(const PageStorageKey('rider-summary-test-ride'));
    expect(summary, findsOneWidget);
    await tester.ensureVisible(summary);
    await tester.pumpAndSettle();
    // Terminal rides now use an expandable summary card.
    await tester.tap(find.descendant(of: summary, matching: find.text('721 DZD')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cancel-test-ride')), findsNothing);
    expect(find.textContaining('رسوم الإلغاء: 0 DZD'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
