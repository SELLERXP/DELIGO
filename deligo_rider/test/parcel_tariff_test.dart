import 'package:flutter_test/flutter_test.dart';
import '../lib/test_tariff.dart';
import '../lib/ride_history_service.dart';

void main(){
  test('Independent parcel estimate and fixed size fees',(){
    final p=TestTariff.parcelOffline;
    expect(p.estimate(10000,parcelSize:'small'),450);
    expect(p.estimate(10000,parcelSize:'medium'),550);
    expect(p.estimate(10000,parcelSize:'large'),650);
    expect(p.estimate(100,parcelSize:'medium'),300);
    expect(TestTariff.offline.estimate(10000),500);
    expect(p.estimate(500001,parcelSize:'small'),null);
    expect(()=>p.estimate(10000,parcelSize:'bad'),throwsFormatException);
  });
  test('Old history stays ride; saved parcel preserves type and stage',(){
    final row=<String,Object?>{
      'id':'test','distance_m':10000,'duration_s':600,'fare_dzd':550,
      'created_at':'2026-12-21T00:00:00Z','currency':'DZD','dispatch_status':'test_completed'
    };
    expect(RiderHistoryItem.fromJson(row).isParcel,false);
    final item=RiderHistoryItem.fromJson({...row,'service_kind':'parcel','parcel_size':'medium'});
    expect(item.isParcel,true);
    expect(item.parcelSize,'medium');
    expect(item.status,TestDispatchStatus.completed);
    expect(item.status.canClose,false);
  });
}
