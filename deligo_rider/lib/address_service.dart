import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class PlaceResult {
  const PlaceResult(this.point, this.label);
  final LatLng point;
  final String label;
  static bool validPoint(LatLng p) =>
      p.latitude.isFinite && p.longitude.isFinite &&
      p.latitude >= 18 && p.latitude <= 38 &&
      p.longitude >= -9 && p.longitude <= 13;
  static String cleanLabel(Object? raw) {
    if (raw is! String) return '';
    final cleaned=raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    return String.fromCharCodes(cleaned.runes.take(180));
  }
  static PlaceResult? parse(Object? raw, {bool requireCountry=true}) {
    if(raw is! Map) return null;
    if(requireCountry && (raw['country_code'] is! String ||
        (raw['country_code'] as String).toLowerCase()!='dz')) return null;
    final lat=raw['lat'],lon=raw['lon'];
    if(lat is! num || lon is! num) return null;
    final point=LatLng(lat.toDouble(),lon.toDouble());
    final label=cleanLabel(raw['formatted']);
    if(!validPoint(point)||label.isEmpty) return null;
    return PlaceResult(point,label);
  }
  Map<String,Object> toLocalJson()=>{'lat':point.latitude,'lon':point.longitude,'formatted':label};
}
enum AddressIssue { invalidKey, quota, connection, invalidResponse }
class AddressFailure implements Exception {
  const AddressFailure(this.issue);
  final AddressIssue issue;
  @override String toString()=>'AddressFailure(${issue.name})';
}

/// Uses the existing Geoapify public app key. No user IDs or account details.
/// A query is sent only for a user-driven search or reverse lookup.
class GeoapifyAddressService {
  GeoapifyAddressService({required this.apiKey,http.Client? client}):_client=client;
  final String apiKey;
  final http.Client? _client;
  String _lang(int language)=>['ar','fr','en'][language.clamp(0,2).toInt()];
  Future<List<dynamic>> _get(String path, Map<String,String> params) async {
    if(apiKey.trim().isEmpty) throw const AddressFailure(AddressIssue.invalidKey);
    final uri=Uri.https('api.geoapify.com',path,{
      ...params,'apiKey':apiKey.trim(),'format':'json',
    });
    try{
      final response=await (_client?.get(uri)??http.get(uri)).timeout(const Duration(seconds:10));
      if(response.statusCode==401||response.statusCode==403) throw const AddressFailure(AddressIssue.invalidKey);
      if(response.statusCode==429) throw const AddressFailure(AddressIssue.quota);
      if(response.statusCode!=200) throw const AddressFailure(AddressIssue.connection);
      final raw=jsonDecode(utf8.decode(response.bodyBytes));
      if(raw is! Map || raw['results'] is! List) throw const AddressFailure(AddressIssue.invalidResponse);
      return raw['results'] as List;
    }on AddressFailure{rethrow;}
    on FormatException {throw const AddressFailure(AddressIssue.invalidResponse);}
    catch(_){throw const AddressFailure(AddressIssue.connection);}
  }
  Future<List<PlaceResult>> search(String text,int language,{LatLng? bias,bool citiesOnly=false,bool submitted=false})async{
    final q=text.trim();
    if(q.runes.length<(citiesOnly?2:3)||q.runes.length>100) return const [];
    final parameters=<String,String>{
      'text':q,'lang':_lang(language),'limit':'5','filter':'countrycode:dz',
      if(citiesOnly) 'type':'city',
      if(bias!=null&&PlaceResult.validPoint(bias)) 'bias':'proximity:${bias.longitude},${bias.latitude}',
    };
    final raw=await _get(submitted?'/v1/geocode/search':'/v1/geocode/autocomplete',parameters);
    final results=<PlaceResult>[];
    final seen=<String>{};
    for(final item in raw){
      final p=PlaceResult.parse(item);
      if(p!=null && seen.add('${p.point.latitude}|${p.point.longitude}|${p.label}')) results.add(p);
      if(results.length==5)break;
    }
    return results;
  }
  Future<String?> reverse(LatLng point,int language)async{
    if(!PlaceResult.validPoint(point))return null;
    final raw=await _get('/v1/geocode/reverse',{
      'lat':point.latitude.toStringAsFixed(6),'lon':point.longitude.toStringAsFixed(6),
      'lang':_lang(language),'limit':'1',
    });
    for(final item in raw){
      final result=PlaceResult.parse(item);
      if(result==null)continue;
      // We only use the returned *label*. The selected coordinates are never
      // snapped to or replaced by a geocoder result.
      final distance=(item as Map)['distance'];
      if(distance is num && (!distance.isFinite||distance>2000||distance<0))continue;
      return result.label;
    }
    return null;
  }
}
