import 'package:deligo_driver/driver_market_home.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('vehicle compatibility is descriptive and rejects unsupported combinations',(){
    expect(marketVehicleCompatible(null,'ride'),isFalse);
    expect(marketVehicleCompatible('car','ride'),isTrue);
    expect(marketVehicleCompatible('minibus','intercity'),isTrue);
    expect(marketVehicleCompatible('bicycle','ride'),isFalse);
    expect(marketVehicleCompatible('bicycle','food'),isTrue);
    expect(marketVehicleCompatible('heavy_truck','parcel'),isTrue);
    expect(marketVehicleCompatible('heavy_truck','food'),isFalse);
    expect(marketVehicleCompatible('car','unknown'),isFalse);
  });
}
