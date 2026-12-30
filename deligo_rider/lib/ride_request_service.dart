import 'dart:math';

import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A UUID for safe, idempotent retry of the same test request.
String newRideRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class SavedTestRide {
  const SavedTestRide({
    required this.id,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.fareDzd,
  });

  final String id;
  final int distanceMeters;
  final int durationSeconds;
  final int fareDzd;

  factory SavedTestRide.fromJson(Object? value) {
    if (value is! Map ||
        value['id'] is! String ||
        value['status'] != 'test_requested' ||
        value['is_test'] != true ||
        value['currency'] != 'DZD' ||
        value['distance_m'] is! num ||
        value['duration_s'] is! num ||
        value['fare_dzd'] is! num) {
      throw const FormatException('Invalid test ride response');
    }
    return SavedTestRide(
      id: value['id'] as String,
      distanceMeters: (value['distance_m'] as num).toInt(),
      durationSeconds: (value['duration_s'] as num).toInt(),
      fareDzd: (value['fare_dzd'] as num).toInt(),
    );
  }
}

class RideRequestService {
  const RideRequestService();

  Future<SavedTestRide> create({
    required String clientRequestId,
    required LatLng pickup,
    required LatLng destination,
    int? parcelWeightG,
    String? recipientAlias,
    String? recipientDemoPhone,
  }) async {
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session == null) throw const FormatException('Sign in required');

    if (parcelWeightG != null) {
      if(parcelWeightG<100||parcelWeightG>100000)throw const FormatException('Invalid parcel weight');
      // Never send a parcel to the older ride-only Edge deployment.
      final capability = await client.functions.invoke(
        'smooth-service',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'action': 'parcel_capability'},
      ).timeout(const Duration(seconds: 12));
      final value=capability.data;
      if(value is! Map || value['parcel_weight_enabled']!=true) {
        throw const FormatException('Parcel function not deployed');
      }
    }
    final response = await client.functions.invoke(
      'smooth-service',
      headers: {'Authorization': 'Bearer ${session.accessToken}'},
      body: {
        'client_request_id': clientRequestId,
        'pickup_lat': pickup.latitude,
        'pickup_lon': pickup.longitude,
        'destination_lat': destination.latitude,
        'destination_lon': destination.longitude,
        if(parcelWeightG!=null) ...{
          'service_kind':'parcel','parcel_weight_g':parcelWeightG,
          'recipient_alias':recipientAlias,'recipient_demo_phone':recipientDemoPhone,
        },
      },
    ).timeout(const Duration(seconds: 35));

    final data = response.data;
    if (data is! Map || data['ride'] == null) {
      throw const FormatException('Invalid test ride response');
    }
    final ride=data['ride'];
    if(parcelWeightG!=null && (ride is! Map || ride['service_kind']!='parcel' || ride['parcel_weight_g']!=parcelWeightG)) {
      throw const FormatException('Parcel save not confirmed');
    }
    return SavedTestRide.fromJson(ride);
  }
}
