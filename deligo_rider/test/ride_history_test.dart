import 'package:deligo_rider/ride_history.dart';
import 'package:deligo_rider/ride_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> row(String status) => {
  'id': '963b0000-0000-4000-8000-000000000000',
  'distance_m': 15500, 'duration_s': 960, 'fare_dzd': 721,
  'currency': 'DZD', 'created_at': '2026-12-20T09:00:00Z',
  'dispatch_status': status,
};

void main() {
  test('history parses requested and accepted, including server fare', () {
    final list = RiderHistoryItem.listFromJson([
      row('test_requested'), row('test_accepted'),
    ]);
    expect(list.first.status, TestDispatchStatus.requested);
    expect(list.last.status, TestDispatchStatus.accepted);
    expect(list.last.fareDzd, 721);
    expect(list.last.distanceMeters, 15500);
  });

  test('all lifecycle statuses parse from the database', () {
    final list = RiderHistoryItem.listFromJson([
      row('test_requested'), row('test_accepted'), row('test_arrived'),
      row('test_in_progress'), row('test_completed'),
    ]);
    expect(list.map((e) => e.status), [
      TestDispatchStatus.requested, TestDispatchStatus.accepted,
      TestDispatchStatus.arrived, TestDispatchStatus.inProgress,
      TestDispatchStatus.completed,
    ]);
  });

  test('history accepts empty response and rejects unexpected values', () {
    expect(RiderHistoryItem.listFromJson([]), isEmpty);
    expect(() => RiderHistoryItem.listFromJson({'ride': row('test_accepted')}),
      throwsFormatException);
    expect(() => RiderHistoryItem.fromJson(row('real_accepted')), throwsFormatException);
    expect(() => RiderHistoryItem.fromJson({...row('test_requested'), 'currency': 'USD'}),
      throwsFormatException);
    expect(() => RiderHistoryItem.fromJson({...row('test_requested'), 'fare_dzd': -1}),
      throwsFormatException);
  });

  testWidgets('manual refresh displays acceptance and later returns to waiting', (tester) async {
    var status = 'test_requested';
    Future<List<RiderHistoryItem>> load() async => [
      RiderHistoryItem.fromJson(row(status)),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: RideHistoryPanel(language: 0, loadHistory: load),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('في انتظار السائق'), findsOneWidget);

    status = 'test_accepted';
    await tester.tap(find.byKey(const ValueKey('refresh-ride-history')));
    await tester.pumpAndSettle();
    expect(find.text('تم قبول الرحلة'), findsOneWidget);
    expect(find.text('في انتظار السائق'), findsNothing);

    for (final entry in {
      'test_arrived': 'وصل السائق',
      'test_in_progress': 'الرحلة جارية',
      'test_completed': 'تم إنهاء الرحلة',
    }.entries) {
      status = entry.key;
      await tester.tap(find.byKey(const ValueKey('refresh-ride-history')));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
    }

    status = 'test_requested';
    await tester.tap(find.byKey(const ValueKey('refresh-ride-history')));
    await tester.pumpAndSettle();
    expect(find.text('في انتظار السائق'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('newly saved ride triggers a history reload', (tester) async {
    var count = 0;
    Future<List<RiderHistoryItem>> load() async {
      count++;
      return [RiderHistoryItem.fromJson(row('test_accepted'))];
    }

    Widget app(String? savedId) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RideHistoryPanel(language: 2, latestSavedId: savedId, loadHistory: load),
        ),
      ),
    );
    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    expect(count, 1);
    expect(find.text('Ride accepted'), findsOneWidget);
    await tester.pumpWidget(app('new-ride'));
    await tester.pumpAndSettle();
    expect(count, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
