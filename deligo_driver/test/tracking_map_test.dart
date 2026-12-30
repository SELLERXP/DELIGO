import 'package:deligo_driver/tracking_map.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> simulated() => {
  'latitude': 36.75, 'longitude': 3.05, 'progress_percent': 40,
  'source': 'simulation', 'updated_at': '2026-12-20T20:00:00Z',
};
Map<String, Object> device() => {
  'latitude': 36.75, 'longitude': 3.05, 'accuracy_m': 25.0,
  'source': 'device', 'updated_at': '2026-12-20T20:00:00Z',
};

void main() {
  test('simulation source retains progress', () {
    final sample = TrackingSample.fromJson(simulated());
    expect(sample.source, TrackingSource.simulation);
    expect(sample.progress, 40);
    expect(sample.accuracyMeters, isNull);
  });

  test('device location exposes accuracy but never route progress', () {
    final sample = TrackingSample.fromJson(device());
    expect(sample.source, TrackingSource.device);
    expect(sample.point.latitude, 36.75);
    expect(sample.accuracyMeters, 25);
    expect(sample.progress, isNull);
  });

  test('unknown source and impossible location / accuracy are rejected', () {
    expect(() => TrackingSample.fromJson({...simulated(), 'source': 'verified_gps'}), throwsFormatException);
    expect(() => TrackingSample.fromJson({...simulated(), 'latitude': 91}), throwsFormatException);
    expect(() => TrackingSample.fromJson({...simulated(), 'progress_percent': 101}), throwsFormatException);
    expect(() => TrackingSample.fromJson({...device(), 'accuracy_m': -1}), throwsFormatException);
    expect(() => TrackingSample.fromJson({...device(), 'accuracy_m': 10001}), throwsFormatException);
  });
}
