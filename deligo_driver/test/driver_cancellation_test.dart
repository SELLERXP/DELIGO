import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_driver/driver_api.dart';

void main() {
  Map<String, dynamic> row(String status) => {
    'id': 'ride-id', 'assignment_id': 'assignment-id', 'distance_m': 15500,
    'duration_s': 960, 'fare_dzd': 721, 'currency': 'DZD',
    'created_at': '2026-12-20T10:00:00Z', 'dispatch_status': status,
    'closed_by': 'rider', 'close_reason': 'other',
    'pickup_lat': 36.75, 'pickup_lon': 3.05,
  };
  test('terminal records are history only and hide endpoints', () {
    final snapshot = DriverSnapshot.fromJson({
      'approved': true, 'available': true, 'offers': [], 'active': null,
      'history': [row('test_cancelled'), row('test_released'), row('test_ended_early')],
    });
    expect(snapshot.history.map((ride) => ride.stage), [
      DriverRideStage.cancelled, DriverRideStage.released, DriverRideStage.endedEarly,
    ]);
    for (final ride in snapshot.history) {
      expect(ride.stage.isTerminal, isTrue);
      expect(ride.stage.next, isNull);
      expect(ride.pickup, isNull);
      expect(ride.destination, isNull);
    }
    expect(snapshot.active, isNull);
    expect(snapshot.offers, isEmpty);
  });
  test('active assignment cannot parse terminal stage', () {
    expect(() => TestRide.fromJson(row('test_cancelled'), assigned: true), throwsFormatException);
  });
}
