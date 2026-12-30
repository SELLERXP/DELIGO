import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_admin/pricing_panel.dart';

void main(){
  test('admin preview uses same integer rounding and minimum',(){
    final p=PricingVersion.fromJson({'id':'v','base_dzd':100,'per_km_dzd':40,'minimum_dzd':150,
      'commission_pct':10,'created_at':'2026-12-21T01:00:00Z'});
    expect(p.fare(10000),500);
    expect(p.cut(500),50);
    expect(p.fare(1000),150);
    expect(p.cut(155),16);
  });
  test('unauthorized pricing response and out-of-range values fail closed',(){
    expect(()=>PricingSnapshot.fromJson({'approved':false}),throwsFormatException);
    expect(()=>PricingVersion.fromJson({'id':'v','base_dzd':100,'per_km_dzd':40,'minimum_dzd':150,
      'commission_pct':31,'created_at':'2026-12-21T01:00:00Z'}),throwsFormatException);
  });
}
