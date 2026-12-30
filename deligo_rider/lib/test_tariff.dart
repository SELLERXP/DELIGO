import 'dart:math' as math;
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';

class TestTariff {
  const TestTariff({required this.id,required this.baseDzd,required this.perKmDzd,required this.minimumDzd,this.perKgDzd,this.minWeightG=100,this.maxWeightG=30000});
  static const offline=TestTariff(id:'offline',baseDzd:100,perKmDzd:40,minimumDzd:150);
  static const parcelOffline=TestTariff(id:'offline-parcel',baseDzd:150,perKmDzd:30,minimumDzd:200,perKgDzd:10);
  static int sizeFee(String size)=>switch(size){'small'=>0,'medium'=>100,'large'=>200,_=>throw const FormatException('Invalid parcel size')};
  final String id;
  final int baseDzd,perKmDzd,minimumDzd;
  final int? perKgDzd;
  final int minWeightG,maxWeightG;
  bool allowsWeight(int g)=>g>=minWeightG&&g<=maxWeightG;
  int weightFee(int grams){
    if(!allowsWeight(grams)||perKgDzd==null)throw const FormatException('Invalid weight tariff');
    return (grams*perKgDzd!+500)~/1000;
  }
  factory TestTariff.fromJson(Object? value) {
    if(value is! Map||value['approved']!=true||value['id'] is! String)throw const FormatException('Pricing unavailable');
    int field(String key,int min,int max){
      final n=value[key];
      if(n is! num||!n.isFinite||n%1!=0||n<min||n>max)throw const FormatException('Invalid tariff');
      return n.toInt();
    }
    return TestTariff(id:value['id'] as String,baseDzd:field('base_dzd',50,300),
      perKmDzd:field('per_km_dzd',20,100),minimumDzd:field('minimum_dzd',100,500),
      perKgDzd:value['parcel_per_kg_dzd']==null?null:field('parcel_per_kg_dzd',0,100),
      minWeightG:value['parcel_min_weight_g']==null?100:field('parcel_min_weight_g',100,100000),
      maxWeightG:value['parcel_max_weight_g']==null?30000:field('parcel_max_weight_g',100,100000));
  }
  int? estimate(double meters, {String? parcelSize,int? parcelWeightG}) {
    if(parcelWeightG!=null&&(parcelSize!=null||!allowsWeight(parcelWeightG)||perKgDzd==null))return null;
    if(!meters.isFinite||meters<0||meters>500000)return null;
    final distance=meters.round();
    if(distance<1)return null;
    return math.max(minimumDzd,baseDzd+((distance*perKmDzd+500)~/1000))+(parcelWeightG!=null?weightFee(parcelWeightG):parcelSize==null?0:sizeFee(parcelSize));
  }
  static Future<TestTariff> load({bool parcel=false}) async {
    final raw=await Supabase.instance.client.rpc(parcel?'deligo_rider_parcel_pricing':'deligo_rider_test_pricing').timeout(const Duration(seconds:12));
    final data=raw is String?jsonDecode(raw):raw;
    final tariff=TestTariff.fromJson(data);
    if(parcel&&(tariff.perKgDzd==null||data is! Map||data['parcel_min_weight_g']==null||data['parcel_max_weight_g']==null||tariff.minWeightG>tariff.maxWeightG))throw const FormatException('Weight limits not deployed');
    return tariff;
  }
}
