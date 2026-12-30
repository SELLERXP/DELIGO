import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'routing_service.dart';
import 'tracking_map.dart';

class ArrivalEstimate extends StatefulWidget{
  const ArrivalEstimate({super.key,required this.sample,required this.pickup,required this.apiKey,required this.language});
  final TrackingSample sample;final LatLng pickup;final String apiKey;final int language;
  @override State<ArrivalEstimate> createState()=>_ArrivalEstimateState();
}
class _ArrivalEstimateState extends State<ArrivalEstimate>{
  DateTime? requested,received;
  LatLng? target;int? minutes;bool busy=false,error=false;
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  bool get fresh{
    final age=DateTime.now().difference(widget.sample.updatedAt);
    return widget.sample.source==TrackingSource.device&&age.inSeconds>=-5&&age.inSeconds<=45&&(widget.sample.accuracyMeters??9999)<=200;
  }
  Future<void> estimate()async{
    if(busy||!fresh)return;
    final p=widget.pickup,s=widget.sample.point;
    setState((){busy=true;requested=DateTime.now();error=false;minutes=null;});
    try{
      final n=await GeoapifyRoutingService(apiKey:widget.apiKey).calculate(s,p);
      if(!mounted||p!=widget.pickup||!fresh)return;
      setState((){received=DateTime.now();target=p;minutes=n.estimatedMinutes;});
    }catch(_){if(mounted)setState(()=>error=true);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    final valid=fresh&&minutes!=null&&target==widget.pickup&&received!=null&&DateTime.now().difference(received!).inSeconds<60;
    final wait=requested!=null&&DateTime.now().difference(requested!).inSeconds<30;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      OutlinedButton.icon(onPressed:busy||wait||!fresh?null:estimate,icon:const Icon(Icons.timer_outlined),label:Text(t('تقدير وصول السائق','Estimer l’arrivée','Estimate arrival'))),
      if(busy)const LinearProgressIndicator()
      else if(valid)Text(t('الوصول المتوقع: حوالي $minutes دقيقة (تقدير طريق، دون حركة مرور حية).','Arrivée : ~$minutes min (route, sans trafic en direct).','Arrival: ~$minutes min (route estimate, no live traffic).'))
      else if(!fresh)Text(t('يتطلب موقعًا حديثًا ودقة مناسبة','Position récente et précise requise','Recent, sufficiently accurate location required'))
      else if(error)Text(t('تعذر حساب الوصول','Estimation indisponible','Arrival estimate unavailable')),
    ]);
  }
}
