import 'package:flutter_test/flutter_test.dart';
import '../lib/deligo_service_location.dart';

void main(){
  test('map location is preserved through the existing text fields',(){
    final value=deligoServiceLocation(35.001234,-1.123456,'عنوان تجريبي');
    expect(deligoServiceCoordinates(value),'35.001234,-1.123456');
    expect(value.length,lessThanOrEqualTo(220));
  });
  test('plain address remains valid but is not misidentified as GPS',(){
    expect(deligoServiceCoordinates('Alger centre'),isNull);
    expect(deligoServiceCoordinates('GPS 99,3'),isNull);
    expect(deligoServiceCoordinates('GPS 36,3 extra'),isNull);
  });
  test('long map label does not truncate coordinates',(){
    final value=deligoServiceLocation(36,3,List.filled(230,'a').join());
    expect(value.length,lessThanOrEqualTo(220));
    expect(deligoServiceCoordinates(value),'36.0,3.0');
  });
}
