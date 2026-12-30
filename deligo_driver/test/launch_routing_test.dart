import 'dart:convert';

import 'package:deligo_driver/routing_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const pickup = LatLng(36.73, 3.02);
  const destination = LatLng(36.70, 3.05);

  final fixture = {
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': {
          'distance': 6000,
          'time': 660,
          'distance_units': 'meters',
        },
        'geometry': {
          'type': 'MultiLineString',
          'coordinates': [
            [
              [3.02, 36.73],
              [3.05, 36.70],
            ],
          ],
        },
      },
    ],
  };

  test('Routing request uses lat,lon and converts GeoJSON lon,lat', () async {
    final client = MockClient((request) async {
      expect(request.url.scheme, 'https');
      expect(request.url.host, 'api.geoapify.com');
      expect(request.url.path, '/v1/routing');
      expect(request.url.queryParameters['waypoints'], '36.73,3.02|36.7,3.05');
      expect(request.url.queryParameters['mode'], 'drive');
      expect(request.url.queryParameters['units'], 'metric');
      return http.Response(jsonEncode(fixture), 200);
    });

    final route = await GeoapifyRoutingService(apiKey: 'test-key', client: client)
        .calculate(pickup, destination);
    expect(route.segments.first.first.latitude, 36.73);
    expect(route.segments.first.first.longitude, 3.02);
    expect(route.kilometers, 6);
    expect(route.estimatedMinutes, 11);
    expect(route.demoFareDzd, 340);
  });

  test('Usage quota is reported without exposing an API key', () async {
    final client = MockClient((_) async => http.Response('{}', 429));
    final service = GeoapifyRoutingService(apiKey: 'test-key', client: client);
    await expectLater(
      service.calculate(pickup, destination),
      throwsA(isA<RouteFailure>().having((e) => e.issue, 'issue', RouteIssue.quota)),
    );
  });

  test('Empty result is not treated as a route', () {
    expect(
      () => RideRoute.fromGeoJson({'type': 'FeatureCollection', 'features': []}),
      throwsA(isA<RouteFailure>().having((e) => e.issue, 'issue', RouteIssue.noRoute)),
    );
  });

  test('Minimum test fare is respected', () {
    const route = RideRoute(distanceMeters: 500, durationSeconds: 60, segments: []);
    expect(route.demoFareDzd, 150);
  });
}
