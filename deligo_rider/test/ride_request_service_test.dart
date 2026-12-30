import 'package:deligo_rider/ride_request_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('request ID is a version 4 UUID', () {
    final id = newRideRequestId();
    expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });
  test('only an explicitly marked test ride is accepted', () {
    final ride = {
      'id': 'test-request',
      'status': 'test_requested',
      'is_test': true,
      'distance_m': 5000,
      'duration_s': 600,
      'fare_dzd': 300,
      'currency': 'DZD',
    };
    expect(SavedTestRide.fromJson(ride).fareDzd, 300);
    expect(() => SavedTestRide.fromJson({...ride, 'is_test': false}), throwsFormatException);
  });
}
