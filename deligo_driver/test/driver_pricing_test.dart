import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_driver/driver_api.dart';

void main(){
  Map<String,Object> row()=>{'id':'test-id','distance_m':10000,'duration_s':600,'fare_dzd':500,
    'currency':'DZD','created_at':'2026-12-21T01:00:00Z'};
  test('old rides have no invented commission',(){
    final ride=TestRide.fromJson(row());
    expect(ride.commissionDzd,isNull);
    expect(ride.driverNetDzd,isNull);
  });
  test('new rides use saved split',(){
    final ride=TestRide.fromJson({...row(),'commission_dzd':50,'driver_net_dzd':450});
    expect(ride.commissionDzd,50);
    expect(ride.driverNetDzd,450);
  });
  test('invalid split is rejected',(){
    expect(()=>TestRide.fromJson({...row(),'commission_dzd':50,'driver_net_dzd':500}),throwsFormatException);
  });
}
