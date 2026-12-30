import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

enum RouteIssue { noRoute, invalidKey, quota, connection, invalidResponse }

class RouteFailure implements Exception {
  const RouteFailure(this.issue);
  final RouteIssue issue;

  // Do not include requests, response bodies, URLs or API keys in diagnostics.
  @override
  String toString() => 'RouteFailure(${issue.name})';
}

class RideRoute {
  const RideRoute({
    required this.distanceMeters,
    required this.durationSeconds,
    required this.segments,
  });

  final double distanceMeters;
  final double durationSeconds;
  final List<List<LatLng>> segments;

  double get kilometers => distanceMeters / 1000;
  int get estimatedMinutes => (durationSeconds / 60).ceil();

  /// Provisional demo fare, not a legally approved or production tariff.
  /// Final fares must eventually be calculated and stored on the server.
  int get demoFareDzd => math.max(150, (100 + kilometers * 40).round());

  factory RideRoute.fromGeoJson(Object? document) {
    if (document is! Map<String, dynamic> ||
        document['type'] != 'FeatureCollection') {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }

    final features = document['features'];
    if (features is! List) {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }
    if (features.isEmpty) {
      throw const RouteFailure(RouteIssue.noRoute);
    }

    final feature = features.first;
    if (feature is! Map<String, dynamic>) {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }
    final properties = feature['properties'];
    final geometry = feature['geometry'];
    if (properties is! Map<String, dynamic> ||
        geometry is! Map<String, dynamic>) {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }
    final distance = properties['distance'];
    final time = properties['time'];
    if (distance is! num || time is! num ||
        !distance.isFinite || !time.isFinite || distance < 0 || time < 0) {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }
    if (properties['distance_units'] != null &&
        properties['distance_units'] != 'meters') {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }

    final coords = geometry['coordinates'];
    if (coords is! List) {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }
    final List<dynamic> rawLines;
    if (geometry['type'] == 'MultiLineString') {
      rawLines = coords;
    } else if (geometry['type'] == 'LineString') {
      rawLines = [coords];
    } else {
      throw const RouteFailure(RouteIssue.invalidResponse);
    }

    final segments = <List<LatLng>>[];
    for (final rawLine in rawLines) {
      if (rawLine is! List) {
        throw const RouteFailure(RouteIssue.invalidResponse);
      }
      final line = <LatLng>[];
      for (final point in rawLine) {
        if (point is! List || point.length < 2 ||
            point[0] is! num || point[1] is! num) {
          throw const RouteFailure(RouteIssue.invalidResponse);
        }
        // GeoJSON uses longitude first, unlike the request's lat,lon format.
        final longitude = (point[0] as num).toDouble();
        final latitude = (point[1] as num).toDouble();
        if (!longitude.isFinite || !latitude.isFinite ||
            longitude < -180 || longitude > 180 ||
            latitude < -90 || latitude > 90) {
          throw const RouteFailure(RouteIssue.invalidResponse);
        }
        line.add(LatLng(latitude, longitude));
      }
      if (line.length >= 2) segments.add(List<LatLng>.unmodifiable(line));
    }
    if (segments.isEmpty) {
      throw const RouteFailure(RouteIssue.noRoute);
    }
    return RideRoute(
      distanceMeters: distance.toDouble(),
      durationSeconds: time.toDouble(),
      segments: List<List<LatLng>>.unmodifiable(segments),
    );
  }
}

class GeoapifyRoutingService {
  const GeoapifyRoutingService({required this.apiKey, this.client});

  final String apiKey;
  final http.Client? client;

  Future<RideRoute> calculate(LatLng pickup, LatLng destination) async {
    final key = apiKey.trim();
    if (key.isEmpty) throw const RouteFailure(RouteIssue.invalidKey);
    if (pickup.latitude == destination.latitude &&
        pickup.longitude == destination.longitude) {
      throw const RouteFailure(RouteIssue.noRoute);
    }

    final uri = Uri.https('api.geoapify.com', '/v1/routing', {
      'waypoints': '${pickup.latitude},${pickup.longitude}|${destination.latitude},${destination.longitude}',
      'mode': 'drive',
      'units': 'metric',
      'format': 'geojson',
      'apiKey': key,
    });

    final activeClient = client ?? http.Client();
    try {
      final response = await activeClient.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const RouteFailure(RouteIssue.invalidKey);
      }
      if (response.statusCode == 429) {
        throw const RouteFailure(RouteIssue.quota);
      }
      if (response.statusCode == 400 || response.statusCode == 404) {
        throw const RouteFailure(RouteIssue.noRoute);
      }
      if (response.statusCode != 200) {
        throw const RouteFailure(RouteIssue.connection);
      }
      return RideRoute.fromGeoJson(jsonDecode(response.body));
    } on RouteFailure {
      rethrow;
    } on FormatException {
      throw const RouteFailure(RouteIssue.invalidResponse);
    } on TimeoutException {
      throw const RouteFailure(RouteIssue.connection);
    } on http.ClientException {
      throw const RouteFailure(RouteIssue.connection);
    } catch (_) {
      throw const RouteFailure(RouteIssue.connection);
    } finally {
      if (client == null) activeClient.close();
    }
  }
}
