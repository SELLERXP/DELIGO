import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_driver/driver_api.dart';

Map<String, Object> testRide() => {
  'id': 'test-id', 'distance_m': 15500, 'duration_s': 960, 'fare_dzd': 721,
  'currency': 'DZD', 'created_at': '2026-12-19T01:00:00Z',
};

void main() {
  test('unapproved driver receives no offers or private details', () {
    final snap = DriverSnapshot.fromJson({
      'approved': false, 'available': true, 'offers': [testRide()], 'active': testRide(),
    });
    expect(snap.approved, isFalse);
    expect(snap.available, isFalse);
    expect(snap.offers, isEmpty);
    expect(snap.active, isNull);
  });

  test('offer parses fare and distance, never exposes coordinates', () {
    final snap = DriverSnapshot.fromJson({
      'approved': true, 'available': true,
      'offers': [{...testRide(), 'pickup_lat': 36.73, 'pickup_lon': 3.05}],
      'active': null,
    });
    expect(snap.offers.single.fareDzd, 721);
    expect(snap.offers.single.distanceMeters, 15500);
    expect(snap.offers.single.pickup, isNull);
  });

  test('assigned ride includes the authorized test points, excludes offers', () {
    final snap = DriverSnapshot.fromJson({
      'approved': true, 'available': true, 'offers': [testRide()],
      'active': {
        ...testRide(), 'dispatch_status': 'test_accepted', 'pickup_lat': 36.73, 'pickup_lon': 3.05,
        'destination_lat': 36.71, 'destination_lon': 3.13,
      },
    });
    expect(snap.active!.pickup, '36.73000, 3.05000');
    expect(snap.active!.destination, '36.71000, 3.13000');
    expect(snap.offers, isEmpty);
  });

  test('unavailable driver never shows offers', () {
    final snap = DriverSnapshot.fromJson({
      'approved': true, 'available': false, 'offers': [testRide()], 'active': null,
    });
    expect(snap.offers, isEmpty);
  });

  test('driver advances one stage at a time and cannot release a started ride', () {
    expect(DriverRideStage.accepted.next, DriverRideStage.arrived);
    expect(DriverRideStage.arrived.next, DriverRideStage.inProgress);
    expect(DriverRideStage.inProgress.next, DriverRideStage.completed);
    expect(DriverRideStage.completed.next, isNull);
    expect(DriverRideStage.inProgress.canRelease, isFalse);
    expect(DriverRideStage.arrived.canRelease, isTrue);
  });

  test('completed ride summary hides endpoints and does not occupy an active slot', () {
    final snap = DriverSnapshot.fromJson({
      'approved': true, 'available': true, 'offers': [testRide()], 'active': null,
      'last_completed': {
        ...testRide(), 'dispatch_status': 'test_completed',
        'pickup_lat': 36.73, 'pickup_lon': 3.05,
      },
    });
    expect(snap.active, isNull);
    expect(snap.lastCompleted!.stage, DriverRideStage.completed);
    expect(snap.lastCompleted!.pickup, isNull);
    expect(snap.offers, hasLength(1));
  });

  test('invalid response fails closed', () {
    expect(() => DriverSnapshot.fromJson({'approved': true}), throwsFormatException);
    expect(() => TestRide.fromJson({...testRide(), 'fare_dzd': -1}), throwsFormatException);
    expect(() => TestRide.fromJson(testRide(), assigned: true), throwsFormatException);
  });
}
