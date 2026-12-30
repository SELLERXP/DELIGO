import 'package:deligo_rider/rider_tracking.dart';
import 'package:deligo_rider/tracking_map.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> row() => {
  'available': true, 'pickup_lat': 36.75, 'pickup_lon': 3.05,
  'destination_lat': 36.73, 'destination_lon': 3.08,
  'location': {
    'latitude': 36.74, 'longitude': 3.065, 'progress_percent': 50,
    'source': 'simulation', 'updated_at': '2026-12-20T20:00:00Z',
  },
};

void main() {
  test('own active ride includes simulated sample', () {
    expect(RiderTrackingSnapshot.fromJson(row()).sample!.progress, 50);
  });

  test('own active ride includes optional device sample with accuracy', () {
    final snap = RiderTrackingSnapshot.fromJson({...row(), 'location': {
      'latitude': 36.74, 'longitude': 3.065, 'accuracy_m': 30.0,
      'source': 'device', 'updated_at': '2026-12-20T20:00:00Z',
    }});
    expect(snap.available, isTrue);
    expect(snap.sample!.source, TrackingSource.device);
    expect(snap.sample!.accuracyMeters, 30);
    expect(snap.sample!.progress, isNull);
  });

  test('unavailable and expired locations do not display a marker', () {
    final denied = RiderTrackingSnapshot.fromJson({...row(), 'available': false});
    expect(denied.available, isFalse);
    expect(denied.sample, isNull);
    expect(denied.pickup, isNull);
    expect(RiderTrackingSnapshot.fromJson({...row(), 'location': null}).sample, isNull);
  });

  test('malformed response rejected', () {
    expect(() => RiderTrackingSnapshot.fromJson({'available': true}), throwsFormatException);
    expect(() => RiderTrackingSnapshot.fromJson({'available': 1}), throwsFormatException);
  });
}
