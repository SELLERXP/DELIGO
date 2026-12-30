// Text-compatible location for the existing specialist service API.
// No location is sent until the customer explicitly submits their request.
String? deligoServiceCoordinates(String? raw){
  final m=RegExp(r'GPS\s+(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)$').firstMatch(raw?.trim()??'');
  if(m==null)return null;
  final lat=double.tryParse(m.group(1)!),lon=double.tryParse(m.group(2)!);
  if(lat==null||lon==null||!lat.isFinite||!lon.isFinite||
      lat<18||lat>38||lon< -9||lon>13)return null;
  return '$lat,$lon';
}
String deligoServiceLocation(double latitude,double longitude,String? label){
  final gps='GPS ${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';
  if(deligoServiceCoordinates(gps)==null)throw ArgumentError('Invalid location');
  final clean=String.fromCharCodes((label??'').trim().runes.take(170));
  return clean.isEmpty?gps:'$clean · $gps';
}
