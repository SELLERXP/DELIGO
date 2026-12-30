import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import '../lib/address_service.dart';

void main(){
  test('Search is filtered to Algeria and locale; foreign and invalid results discarded',()async{
    final client=MockClient((request)async{
      expect(request.url.host,'api.geoapify.com');
      expect(request.url.path,'/v1/geocode/autocomplete');
      expect(request.url.queryParameters['filter'],'countrycode:dz');
      expect(request.url.queryParameters['lang'],'ar');
      expect(request.url.queryParameters['limit'],'5');
      return http.Response(jsonEncode({'results':[
        {'lat':36.75,'lon':3.05,'country_code':'dz','formatted':'الجزائر'},
        {'lat':36.8,'lon':10.18,'country_code':'tn','formatted':'Tunis'},
        {'lat':91,'lon':3.05,'country_code':'dz','formatted':'Invalid'},
        {'lat':36.75,'lon':3.05,'country_code':'dz','formatted':'الجزائر'}
      ]}),200,headers:{'content-type':'application/json; charset=utf-8'});
    });
    final service=GeoapifyAddressService(apiKey:'test-key',client:client);
    final results=await service.search('الجزائر',0);
    expect(results.length,1);expect(results.first.label,'الجزائر');
    expect(results.first.point.latitude,36.75);
  });
  test('short query does not request Geoapify',()async{
    final service=GeoapifyAddressService(apiKey:'test-key',client:MockClient((_)async=>throw StateError('Unexpected request')));
    expect(await service.search('ab',1),isEmpty);
  });
  test('reverse returns label only, preserving user coordinates',()async{
    final service=GeoapifyAddressService(apiKey:'test',client:MockClient((r)async{
      expect(r.url.path,'/v1/geocode/reverse');
      expect(r.url.queryParameters['lang'],'fr');
      expect(r.url.queryParameters['lat'],'35.890000');
      return http.Response(jsonEncode({'results':[{'country_code':'dz','lat':35.891,'lon':0.71,'formatted':'Relizane','distance':100}]}),200);
    }));
    expect(await service.reverse(const LatLng(35.89,0.71),1),'Relizane');
  });
  test('quota error contains no credential',()async{
    final service=GeoapifyAddressService(apiKey:'test-secret-value',client:MockClient((_)async=>http.Response('denied',429)));
    await expectLater(service.search('Alger',1),throwsA(isA<AddressFailure>().having((e)=>e.issue,'issue',AddressIssue.quota)));
  });
  test('local saved location validation',(){
    const p=PlaceResult(LatLng(36.7,3.0),'Home');
    expect(PlaceResult.parse(p.toLocalJson(),requireCountry:false)!.label,'Home');
    expect(PlaceResult.parse(p.toLocalJson()),isNull);
  });
}
