import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_rider/test_tariff.dart';

void main(){
  test('previous default fare reproduced from integer route meters',(){
    expect(TestTariff.offline.estimate(10000),500);
    expect(TestTariff.offline.estimate(500),150);
    expect(TestTariff.offline.estimate(15525),721);
    expect(TestTariff.offline.estimate(500001),isNull);
  });
  test('current published values replace fixed local rate',(){
    final price=TestTariff.fromJson({'approved':true,'id':'v2','base_dzd':120,'per_km_dzd':50,'minimum_dzd':200});
    expect(price.estimate(10000),620);
    expect(price.estimate(100),200);
  });
  test('denied users cannot parse a tariff',(){
    expect(()=>TestTariff.fromJson({'approved':false}),throwsFormatException);
  });
}
