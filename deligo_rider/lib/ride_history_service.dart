import 'package:supabase_flutter/supabase_flutter.dart';
import 'parcel_weight.dart';

enum TestDispatchStatus {
  requested, accepted, arrived, inProgress, completed, cancelled, endedEarly;
  bool get canClose => this != completed && this != cancelled && this != endedEarly;
}

class RiderHistoryItem {
  const RiderHistoryItem({
    required this.id,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.fareDzd,
    required this.createdAt,
    required this.status,
    this.closedBy,
    this.closeReason,
    this.serviceKind='ride',
    this.parcelSize,
    this.parcelWeightG,
    this.driverName,
    this.driverPhone,
    this.assignmentId,this.vehicleModel,this.vehicleColor,this.vehiclePlate,this.photoVersion,
    this.ratingCount=0,this.ratingAverage,this.myStars,
    this.pickupLat,this.pickupLon,this.destinationLat,this.destinationLon,
  });

  final String id;
  final int distanceMeters;
  final int durationSeconds;
  final int fareDzd;
  final DateTime createdAt;
  final TestDispatchStatus status;
  final String? closedBy;
  final String? closeReason;
  final String serviceKind;
  final String? parcelSize;
  final int? parcelWeightG;
  final String? driverName,driverPhone;
  final String? assignmentId,vehicleModel,vehicleColor,vehiclePlate,photoVersion;
  final int ratingCount;
  final num? ratingAverage;
  final int? myStars;
  final double? pickupLat,pickupLon,destinationLat,destinationLon;
  bool get hasEndpoints=>pickupLat!=null&&pickupLon!=null&&destinationLat!=null&&destinationLon!=null;
  bool get driverAssigned => status == TestDispatchStatus.accepted || status == TestDispatchStatus.arrived || status == TestDispatchStatus.inProgress;
  bool get isParcel=>serviceKind=='parcel';
  bool get isFood=>serviceKind=='food';
  bool get isDelivery=>isParcel||isFood;

  static int _nonNegativeInteger(Object? value) {
    if (value is! num || !value.isFinite || value < 0 || value % 1 != 0) {
      throw const FormatException('Invalid numeric ride summary');
    }
    return value.toInt();
  }

  factory RiderHistoryItem.fromJson(Object? value) {
    if (value is! Map || value['id'] is! String ||
        (value['id'] as String).isEmpty ||
        value['currency'] != 'DZD' || value['created_at'] is! String) {
      throw const FormatException('Invalid ride summary');
    }
    final status = switch (value['dispatch_status']) {
      'test_requested' => TestDispatchStatus.requested,
      'test_accepted' => TestDispatchStatus.accepted,
      'test_arrived' => TestDispatchStatus.arrived,
      'test_in_progress' => TestDispatchStatus.inProgress,
      'test_completed' => TestDispatchStatus.completed,
      'test_cancelled' => TestDispatchStatus.cancelled,
      'test_ended_early' => TestDispatchStatus.endedEarly,
      _ => throw const FormatException('Invalid test dispatch status'),
    };
    final distance = _nonNegativeInteger(value['distance_m']);
    final duration = _nonNegativeInteger(value['duration_s']);
    final fare = _nonNegativeInteger(value['fare_dzd']);
    if (distance <= 0 || distance > 500000 || duration > 86400 ||
        (value['service_kind']!='food'&&fare<100) || fare > 60500) {
      throw const FormatException('Ride summary outside test limits');
    }
    final assigned=status==TestDispatchStatus.accepted||status==TestDispatchStatus.arrived||status==TestDispatchStatus.inProgress;
    final rawPhone=value['driver_phone'];
    final rawName=value['driver_name'];
    String? field(String key,int limit){
      final raw=value[key];
      return raw is String&&raw.trim().isNotEmpty&&raw.length<=limit?raw.trim():null;
    }
    String? uuid(String key){
      final v=field(key,36);
      return v!=null&&RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(v)?v:null;
    }
    double? coord(String key,double min,double max){
      final v=value[key];
      return v is num&&v.isFinite&&v>=min&&v<=max?v.toDouble():null;
    }
    final avg=value['rating_average'],count=value['rating_count'],stars=value['my_stars'];
    return RiderHistoryItem(
      pickupLat:coord('pickup_lat',-90,90),pickupLon:coord('pickup_lon',-180,180),
      destinationLat:coord('destination_lat',-90,90),destinationLon:coord('destination_lon',-180,180),
      assignmentId:assigned||status==TestDispatchStatus.completed?uuid('assignment_id'):null,
      vehicleModel:assigned?field('vehicle_model',60):null,
      vehicleColor:assigned?field('vehicle_color',30):null,
      vehiclePlate:assigned?field('vehicle_plate',24):null,
      photoVersion:assigned?uuid('photo_version'):null,
      ratingCount:assigned&&count is num&&count.isFinite&&count>=0&&count%1==0?count.toInt():0,
      ratingAverage:assigned&&avg is num&&avg.isFinite&&avg>=1&&avg<=5?avg:null,
      myStars:status==TestDispatchStatus.completed&&stars is num&&stars.isFinite&&stars>=1&&stars<=5&&stars%1==0?stars.toInt():null,
      driverName: assigned&&rawName is String&&rawName.trim().isNotEmpty&&rawName.length<=80?rawName.trim():null,
      driverPhone: assigned&&rawPhone is String&&RegExp(r'^\+213[567][0-9]{8}$').hasMatch(rawPhone)?rawPhone:null,
      id: value['id'] as String,
      distanceMeters: distance,
      durationSeconds: duration,
      fareDzd: fare,
      createdAt: DateTime.parse(value['created_at'] as String),
      status: status,
      serviceKind: value['service_kind']=='parcel'?'parcel':value['service_kind']=='food'?'food':'ride',
      parcelSize: value['parcel_size'] is String?value['parcel_size'] as String:null,
      parcelWeightG:readParcelWeight(value['parcel_weight_g']),
      closedBy: value['closed_by'] is String ? value['closed_by'] as String : null,
      closeReason: value['close_reason'] is String ? value['close_reason'] as String : null,
    );
  }

  static List<RiderHistoryItem> listFromJson(Object? value) {
    if (value is! List || value.length > 30) {
      throw const FormatException('Invalid ride history');
    }
    return List<RiderHistoryItem>.unmodifiable(value.map(RiderHistoryItem.fromJson));
  }
}

class RideHistoryService {
  const RideHistoryService();

  Future<String> close(String rideId, String reason, bool early) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) throw const FormatException('Sign in required');
    final result = await client.rpc('deligo_rider_close_test_ride', params: {
      'p_ride_id': rideId, 'p_reason': reason, 'p_end_early': early,
    }).timeout(const Duration(seconds: 15));
    if (result is! String) throw const FormatException('Invalid close result');
    return result;
  }

  Future<List<RiderHistoryItem>> load() async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) throw const FormatException('Sign in required');
    final data = await client.rpc('deligo_rider_test_history_mvp')
        .timeout(const Duration(seconds: 15));
    return RiderHistoryItem.listFromJson(data);
  }
}
