/// Declared weight, not a verified scale measurement. Store whole grams.
int? parseParcelWeight(String input){
  final normalized=input.trim().replaceAllMapped(RegExp('[٠-٩۰-۹]'),(m){
    final n=m[0]!.codeUnitAt(0);
    return (n>=0x6f0?n-0x6f0:n-0x660).toString();
  }).replaceAll(',','.').replaceAll('٫','.');
  if(!RegExp(r'^\d{1,3}(\.\d{1,3})?$').hasMatch(normalized))return null;
  final parts=normalized.split('.');
  final grams=int.parse(parts[0])*1000+(parts.length==1?0:int.parse(parts[1].padRight(3,'0')));
  return grams>=100&&grams<=100000?grams:null;
}
int? readParcelWeight(Object? value){
  if(value==null)return null;
  if(value is! num||!value.isFinite||value%1!=0||value<100||value>100000)
    throw const FormatException('Invalid parcel weight');
  return value.toInt();
}
String formatParcelWeight(int grams){
  final fraction=(grams%1000).toString().padLeft(3,'0').replaceFirst(RegExp(r'0+$'),'');
  return fraction.isEmpty?'${grams~/1000} kg':'${grams~/1000}.$fraction kg';
}
