import 'package:supabase_flutter/supabase_flutter.dart';
import 'parcel_weight.dart';

Map<String, dynamic> _object(Object? value) {
  if (value is! Map) throw const FormatException('Expected JSON object');
  return Map<String, dynamic>.from(value);
}

int _integer(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value % 1 != 0) {
    throw const FormatException('Expected non-negative integer');
  }
  return value.toInt();
}

enum DriverRideStage {
  offered, accepted, arrived, inProgress, completed, released, cancelled, endedEarly;

  DriverRideStage? get next => switch (this) {
    DriverRideStage.accepted => DriverRideStage.arrived,
    DriverRideStage.arrived => DriverRideStage.inProgress,
    DriverRideStage.inProgress => DriverRideStage.completed,
    _ => null,
  };

  bool get canRelease => this == DriverRideStage.accepted || this == DriverRideStage.arrived;

  bool get isTerminal => this == DriverRideStage.completed || this == DriverRideStage.released ||
      this == DriverRideStage.cancelled || this == DriverRideStage.endedEarly;

  String get wireValue => switch (this) {
    DriverRideStage.offered => 'test_requested',
    DriverRideStage.accepted => 'test_accepted',
    DriverRideStage.arrived => 'test_arrived',
    DriverRideStage.inProgress => 'test_in_progress',
    DriverRideStage.completed => 'test_completed',
    DriverRideStage.released => 'test_released',
    DriverRideStage.cancelled => 'test_cancelled',
    DriverRideStage.endedEarly => 'test_ended_early',
  };

  static DriverRideStage fromWire(Object? value) => switch (value) {
    'test_accepted' => DriverRideStage.accepted,
    'test_arrived' => DriverRideStage.arrived,
    'test_in_progress' => DriverRideStage.inProgress,
    'test_completed' => DriverRideStage.completed,
    'test_released' => DriverRideStage.released,
    'test_cancelled' => DriverRideStage.cancelled,
    'test_ended_early' => DriverRideStage.endedEarly,
    _ => throw const FormatException('Invalid trip stage'),
  };
}

class TestRide {
  const TestRide({
    required this.id,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.fareDzd,
    required this.createdAt,
    this.stage = DriverRideStage.offered,
    this.pickup,
    this.destination,
    this.assignmentId,
    this.closedBy,
    this.closeReason,
    this.commissionDzd,
    this.driverNetDzd,
    this.pickupDistanceKm,
    this.serviceKind='ride',this.parcelSize,this.parcelWeightG,this.recipientAlias,this.recipientDemoPhone,
  });

  final String id;
  final int distanceMeters;
  final int durationSeconds;
  final int fareDzd;
  final DateTime createdAt;
  final DriverRideStage stage;
  final String? pickup;
  final String? destination;
  final String? assignmentId;
  final String? closedBy;
  final String? closeReason;
  final int? commissionDzd;
  final int? driverNetDzd;
  final int? pickupDistanceKm;
  final String serviceKind;
  final String? parcelSize,recipientAlias,recipientDemoPhone;
  final int? parcelWeightG;
  bool get isParcel=>serviceKind=='parcel';
  bool get isFood=>serviceKind=='food';
  bool get isDelivery=>isParcel||isFood;

  factory TestRide.fromJson(Object? value, {bool assigned = false, bool completed = false, bool terminal = false}) {
    final row = _object(value);
    final id = row['id'];
    final time = row['created_at'];
    if (id is! String || id.isEmpty || time is! String || row['currency'] != 'DZD') {
      throw const FormatException('Invalid test ride');
    }
    final stage = assigned || completed || terminal
        ? DriverRideStage.fromWire(row['dispatch_status'])
        : DriverRideStage.offered;
    if ((assigned && stage.next == null) ||
        (completed && stage != DriverRideStage.completed) ||
        (terminal && !stage.isTerminal) || (assigned && (completed || terminal))) {
      throw const FormatException('Invalid ride lifecycle state');
    }
    String point(String prefix) {
      final lat = row['${prefix}_lat'];
      final lon = row['${prefix}_lon'];
      if (lat is! num || lon is! num || !lat.isFinite || !lon.isFinite ||
          lat.abs() > 90 || lon.abs() > 180) {
        throw const FormatException('Invalid coordinates');
      }
      return '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
    }

    final fare=_integer(row['fare_dzd']);
    final cut=row['commission_dzd']==null?null:_integer(row['commission_dzd']);
    final net=row['driver_net_dzd']==null?null:_integer(row['driver_net_dzd']);
    if((cut==null)!=(net==null)||(cut!=null&&net!=null&&cut+net!=fare)) {
      throw const FormatException('Invalid stored split');
    }
    return TestRide(
      id: id,
      distanceMeters: _integer(row['distance_m']),
      durationSeconds: _integer(row['duration_s']),
      fareDzd: fare,
      commissionDzd: cut,
      driverNetDzd: net,
      createdAt: DateTime.parse(time),
      stage: stage,
      pickupDistanceKm: row['pickup_distance_km']==null?null:_integer(row['pickup_distance_km']),
      serviceKind: row['service_kind']=='parcel'?'parcel':row['service_kind']=='food'?'food':'ride',
      parcelSize: row['parcel_size'] is String?row['parcel_size'] as String:null,
      parcelWeightG:readParcelWeight(row['parcel_weight_g']),
      recipientAlias: assigned&&row['recipient_alias'] is String?row['recipient_alias'] as String:null,
      recipientDemoPhone: assigned&&row['recipient_demo_phone'] is String?row['recipient_demo_phone'] as String:null,
      pickup: assigned ? point('pickup') : null,
      destination: assigned ? point('destination') : null,
      assignmentId: row['assignment_id'] is String ? row['assignment_id'] as String : null,
      closedBy: row['closed_by'] is String ? row['closed_by'] as String : null,
      closeReason: row['close_reason'] is String ? row['close_reason'] as String : null,
    );
  }
}

class DriverSnapshot {
  const DriverSnapshot({
    required this.approved,
    required this.available,
    required this.offers,
    this.active,
    this.lastCompleted,
    this.history = const [],
    this.nearbyEnabled=false,this.locationReady=false,this.initialKm=3,this.maxKm=12,this.expandSeconds=30,
  });

  final bool approved;
  final bool available;
  final List<TestRide> offers;
  final TestRide? active;
  final TestRide? lastCompleted;
  final List<TestRide> history;
  final bool nearbyEnabled,locationReady;
  final int initialKm,maxKm,expandSeconds;

  factory DriverSnapshot.fromJson(Object? value) {
    final data = _object(value);
    if (data['approved'] is! bool || data['available'] is! bool || data['offers'] is! List) {
      throw const FormatException('Invalid driver response');
    }
    final approved = data['approved'] as bool;
    final available = data['available'] as bool;
    if (!approved) {
      return const DriverSnapshot(approved: false, available: false, offers: []);
    }
    final active = data['active'] == null
        ? null
        : TestRide.fromJson(data['active'], assigned: true);
    final lastCompleted = data['last_completed'] == null
        ? null
        : TestRide.fromJson(data['last_completed'], completed: true);
    final rows = data['offers'] as List;
    final rawHistory = data['history'];
    if (rawHistory != null && (rawHistory is! List || rawHistory.length > 20)) {
      throw const FormatException('Invalid driver history');
    }
    final history = rawHistory is List
        ? List<TestRide>.unmodifiable(rawHistory.map((row) => TestRide.fromJson(row, terminal: true)))
        : <TestRide>[if (lastCompleted != null) lastCompleted];
    return DriverSnapshot(
      approved: true,
      available: available,
      offers: available && active == null
          ? List.unmodifiable(rows.map((row) => TestRide.fromJson(row)))
          : const [],
      active: active,
      lastCompleted: lastCompleted,
      history: history,
      nearbyEnabled:data['nearby_enabled']==true,locationReady:data['location_ready']==true,
      initialKm:data['initial_km']==null?3:_integer(data['initial_km']),
      maxKm:data['max_km']==null?12:_integer(data['max_km']),
      expandSeconds:data['expand_seconds']==null?30:_integer(data['expand_seconds']),
    );
  }
}

class DriverApi {
  const DriverApi();
  SupabaseClient get _client => Supabase.instance.client;

  Future<DriverSnapshot> snapshot() async {
    final value = await _client.rpc('deligo_driver_snapshot').timeout(const Duration(seconds: 18));
    return DriverSnapshot.fromJson(value);
  }

  Future<String> setAvailable(bool available) async {
    final value = await _client.rpc('deligo_driver_set_available',
      params: {'p_available': available}).timeout(const Duration(seconds: 18));
    return _result(value);
  }

  Future<String> accept(String rideId) async {
    final value = await _client.rpc('deligo_driver_accept',
      params: {'p_ride_id': rideId}).timeout(const Duration(seconds: 18));
    return _result(value);
  }

  Future<String> close(TestRide ride, String reason, {required bool early}) async {
    final assignmentId = ride.assignmentId;
    if (assignmentId == null || assignmentId.isEmpty) {
      throw const FormatException('Refresh to obtain assignment');
    }
    final value = await _client.rpc('deligo_driver_close_test_ride', params: {
      'p_ride_id': ride.id, 'p_assignment_id': assignmentId,
      'p_reason': reason, 'p_end_early': early,
    }).timeout(const Duration(seconds: 18));
    return _result(value);
  }

  Future<String> advance(String rideId, DriverRideStage next) async {
    if (next != DriverRideStage.arrived && next != DriverRideStage.inProgress &&
        next != DriverRideStage.completed) {
      throw const FormatException('Invalid requested stage');
    }
    final value = await _client.rpc('deligo_driver_advance', params: {
      'p_ride_id': rideId,
      'p_next_status': next.wireValue,
    }).timeout(const Duration(seconds: 18));
    return _result(value);
  }

  String _result(Object? value) {
    if (value is! String) throw const FormatException('Unexpected driver update');
    return value;
  }
}
