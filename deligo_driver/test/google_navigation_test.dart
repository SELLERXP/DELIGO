import 'package:flutter_test/flutter_test.dart';
import '../lib/navigation_buttons.dart';

void main() {
  test('driving navigation uses the official external Google Maps URL', () {
    final uri = driverGoogleNavigationUri('36.75,3.06')!;
    expect(uri.scheme, 'https');
    expect(uri.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters, {
      'api': '1',
      'destination': '36.75,3.06',
      'travelmode': 'driving',
      'dir_action': 'navigate',
    });
  });
  test('bad or missing coordinates cannot launch navigation', () {
    for (final raw in [null, '', '36', '91,3', '36,181',
      'NaN,3', '36,Infinity', 'https://example.test']) {
      expect(driverGoogleNavigationUri(raw), isNull, reason: 'invalid coordinate');
    }
  });
}
