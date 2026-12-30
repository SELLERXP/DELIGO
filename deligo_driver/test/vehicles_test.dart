import 'package:flutter_test/flutter_test.dart';
import '../lib/deligo_vehicles.dart';

void main(){
  test('vehicle codes are unique, grouped and translated',(){
    expect(deligoVehicles.length,17);
    expect(deligoVehicles.map((v)=>v.code).toSet().length,17);
    expect(deligoVehicles.map((v)=>v.group).toSet(),vehicleGroups.toSet());
    for(final v in deligoVehicles){
      for(final l in [0,1,2])expect(vehicleName(l,v.code),v.name(l));
    }
    expect(vehicleName(2,null),'Not assigned');
  });
}
