import 'package:supabase_flutter/supabase_flutter.dart';
import 'parcel_weight.dart';

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) throw const FormatException('Expected object');
  return Map<String, dynamic>.from(value);
}
String _string(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is! String) throw const FormatException('Invalid string');
  return v;
}
bool _bool(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is! bool) throw const FormatException('Invalid boolean');
  return v;
}
int _int(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is! num || !v.isFinite || v < 0 || v % 1 != 0) {
    throw const FormatException('Invalid count');
  }
  return v.toInt();
}
String? _optional(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v == null) return null;
  if (v is! String) throw const FormatException('Invalid optional string');
  return v;
}
List<T> _list<T>(Object? value, T Function(Object?) parse) {
  if (value is! List || value.length > 50) throw const FormatException('Invalid page');
  return List<T>.unmodifiable(value.map(parse));
}

enum AdminRideState {
  waiting, accepted, arrived, inProgress, completed, cancelled, endedEarly;
  static AdminRideState parse(String value) => switch (value) {
    'test_requested' => waiting,
    'test_accepted' => accepted,
    'test_arrived' => arrived,
    'test_in_progress' => inProgress,
    'test_completed' => completed,
    'test_cancelled' => cancelled,
    'test_ended_early' => endedEarly,
    _ => throw const FormatException('Invalid ride state'),
  };
}

class AdminStats {
  AdminStats.fromJson(Object? value) : data = _parse(value);
  final Map<String, int> data;
  static const keys = [
    'riders_total','riders_enabled','drivers_total','drivers_enabled','drivers_available',
    'rides_total','waiting','active','completed','cancelled','ended_early','completed_test_fare_dzd',
  ];
  static Map<String, int> _parse(Object? value) {
    final row = _map(value);
    return Map.unmodifiable({for (final key in keys) key: _int(row, key)});
  }
  int operator [](String key) => data[key]!;
}

class AdminAccount {
  const AdminAccount({required this.id, required this.name, required this.enabled,
    required this.confirmed, required this.createdAt, this.rideCount, this.available, this.active});
  final String id;
  final String name;
  final bool enabled;
  final bool confirmed;
  final DateTime createdAt;
  final int? rideCount;
  final bool? available;
  final bool? active;
  factory AdminAccount.fromJson(Object? value, {required bool driver}) {
    final r = _map(value);
    return AdminAccount(
      id: _string(r,'id'), name: _string(r,'display_name'), enabled: _bool(r,'enabled'),
      confirmed: _bool(r,'confirmed'), createdAt: DateTime.parse(_string(r,'created_at')),
      rideCount: driver ? null : _int(r,'ride_count'),
      available: driver ? _bool(r,'available') : null,
      active: driver ? _bool(r,'active') : null,
    );
  }
}

class AdminRide {
  const AdminRide({required this.id,required this.riderId, this.driverId,
    required this.distance, required this.duration,required this.fare,required this.createdAt,
    required this.state,this.closedBy,this.closeReason,this.pricingVersionId,this.commissionDzd,this.driverNetDzd,this.serviceKind='ride',this.parcelSize,this.parcelWeightG});
  final String id;
  final String riderId;
  final String? driverId;
  final int distance;
  final int duration;
  final int fare;
  final DateTime createdAt;
  final AdminRideState state;
  final String? closedBy;
  final String? closeReason;
  final String? pricingVersionId;
  final int? commissionDzd,driverNetDzd;
  final String serviceKind;
  final String? parcelSize;
  final int? parcelWeightG;
  bool get isParcel=>serviceKind=='parcel';
  bool get isFood=>serviceKind=='food';
  bool get isDelivery=>isParcel||isFood;
  factory AdminRide.fromJson(Object? value) {
    final r = _map(value);
    final fare=_int(r,'fare_dzd');
    final cut=r['commission_dzd']==null?null:_int(r,'commission_dzd');
    final net=r['driver_net_dzd']==null?null:_int(r,'driver_net_dzd');
    final pricingVersion=_optional(r,'pricing_version_id');
    if((cut==null)!=(net==null)||(r['service_kind']=='food'?(pricingVersion!=null||cut==null):(pricingVersion==null)!=(cut==null))||
        (cut!=null&&net!=null&&cut+net!=fare)) throw const FormatException('Invalid price snapshot');
    return AdminRide(
      serviceKind:r['service_kind']=='parcel'?'parcel':r['service_kind']=='food'?'food':'ride',parcelSize:_optional(r,'parcel_size'),parcelWeightG:readParcelWeight(r['parcel_weight_g']),
      id: _string(r,'id'),riderId: _string(r,'rider_id'),driverId: _optional(r,'driver_id'),
      distance: _int(r,'distance_m'),duration: _int(r,'duration_s'),fare: fare,pricingVersionId:pricingVersion,commissionDzd:cut,driverNetDzd:net,
      createdAt: DateTime.parse(_string(r,'created_at')),state: AdminRideState.parse(_string(r,'state')),
      closedBy: _optional(r,'closed_by'),closeReason: _optional(r,'close_reason'));
  }
}

class AdminAuditEntry {
  const AdminAuditEntry({required this.id,required this.adminId,required this.targetId,
    required this.role,required this.action,required this.createdAt});
  final String id;
  final String adminId;
  final String targetId;
  final String role;
  final String action;
  final DateTime createdAt;
  factory AdminAuditEntry.fromJson(Object? value) {
    final r=_map(value);
    final role=_string(r,'target_role');
    final action=_string(r,'action');
    if (!['rider','driver'].contains(role)||!['approved','enabled','disabled','upload_allowed','application_rejected'].contains(action)) {
      throw const FormatException('Invalid audit action');
    }
    return AdminAuditEntry(id:_string(r,'id'),adminId:_string(r,'admin_id'),
      targetId:_string(r,'target_id'),role:role,action:action,createdAt:DateTime.parse(_string(r,'created_at')));
  }
}

class AdminSnapshot {
  const AdminSnapshot({required this.approved, this.stats,
    this.riders = const [], this.drivers = const [], this.rides = const [], this.audit = const []});
  final bool approved;
  final AdminStats? stats;
  final List<AdminAccount> riders;
  final List<AdminAccount> drivers;
  final List<AdminRide> rides;
  final List<AdminAuditEntry> audit;
  factory AdminSnapshot.fromJson(Object? value) {
    final row = _map(value);
    if (!_bool(row,'approved')) return const AdminSnapshot(approved:false);
    return AdminSnapshot(
      approved: true, stats: AdminStats.fromJson(row['stats']),
      riders: _list(row['riders'], (r) => AdminAccount.fromJson(r, driver:false)),
      drivers: _list(row['drivers'], (r) => AdminAccount.fromJson(r, driver:true)),
      rides: _list(row['rides'], AdminRide.fromJson),
      audit: row['audit']==null?const <AdminAuditEntry>[]:_list(row['audit'],AdminAuditEntry.fromJson),
    );
  }
}

class AdminApi {
  const AdminApi();
  Future<String> manage(String targetId,String role,String action) async {
    final client=Supabase.instance.client;
    if(client.auth.currentUser==null) throw const FormatException('Sign in required');
    final result=await client.rpc('deligo_admin_manage_test_account',params:{
      'p_target_id':targetId,'p_role':role,'p_action':action,
    }).timeout(const Duration(seconds:18));
    if(result is! String) throw const FormatException('Invalid management response');
    return result;
  }
  Future<AdminSnapshot> snapshot() async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) throw const FormatException('Sign in required');
    final data = await client.rpc('deligo_admin_test_snapshot').timeout(const Duration(seconds:18));
    return AdminSnapshot.fromJson(data);
  }
}
