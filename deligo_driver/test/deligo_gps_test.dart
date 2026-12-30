import 'package:flutter_test/flutter_test.dart';
import '../lib/deligo_gps.dart';

void main() {
  final now = DateTime.utc(2026, 12, 26, 12);
  String? issue({double lat = 36.75, double lon = 3.06,
      double accuracy = 80, int age = 0, double maxAccuracy = 100}) =>
    deligoGpsIssue(latitude: lat, longitude: lon, accuracy: accuracy,
      timestamp: now.subtract(Duration(seconds: age)), now: now,
      maxAccuracy: maxAccuracy);

  test('current accurate location inside the existing test bounds is accepted', () {
    expect(issue(), isNull);
    expect(issue(accuracy: 100, age: 30), isNull);
  });
  test('old, invalid, out-of-area and inaccurate readings are distinct', () {
    expect(issue(age: 31), 'stale');
    expect(issue(age: -31), 'stale');
    expect(issue(lat: 40), 'outside');
    expect(issue(accuracy: double.nan), 'invalid_location');
    expect(issue(accuracy: 101), 'accuracy');
  });
  test('a 700m reading is approximate but usable for pickup confirmation and dispatch', () {
    expect(issue(accuracy: 700), 'accuracy');
    expect(issue(accuracy: 700, maxAccuracy: deligoPreviewAccuracy), isNull);
    expect(issue(accuracy: 700, maxAccuracy: deligoDispatchAccuracy), isNull);
    expect(issue(accuracy: 1001, maxAccuracy: deligoDispatchAccuracy), 'accuracy');
    expect(issue(accuracy: 700, age: 31, maxAccuracy: deligoDispatchAccuracy), 'stale');
  });
  test('live trip follows its original server limit without accepting stale readings', () {
    expect(issue(accuracy: 700, maxAccuracy: deligoTrackingAccuracy), isNull);
    expect(issue(accuracy: 10001, maxAccuracy: deligoTrackingAccuracy), 'accuracy');
    expect(issue(accuracy: 700, age: 31, maxAccuracy: deligoTrackingAccuracy), 'stale');
    expect(issue(lat: 99, maxAccuracy: deligoTrackingAccuracy), 'outside');
  });
}
