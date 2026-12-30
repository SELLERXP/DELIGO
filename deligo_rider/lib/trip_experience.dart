import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'ride_history_service.dart';

class RiderDriverDetails extends StatefulWidget{
  const RiderDriverDetails({super.key,required this.item,required this.language});
  final RiderHistoryItem item;final int language;
  @override State<RiderDriverDetails> createState()=>_RiderDriverDetailsState();
}
class _RiderDriverDetailsState extends State<RiderDriverDetails> with WidgetsBindingObserver{
  final _client=Supabase.instance.client;
  String? _owner;
  MemoryImage? _image;
  int _generation=0;
  bool _foreground=true,_loading=false;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override void initState(){
    super.initState();_owner=_client.auth.currentUser?.id;
    _foreground=WidgetsBinding.instance.lifecycleState==null||WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);unawaited(_load());
  }
  void _clear(){_generation++;_image?.evict();_image=null;_loading=false;}
  Future<void> _load()async{
    _clear();
    final id=widget.item.assignmentId,v=widget.item.photoVersion,g=_generation;
    if(!_foreground||!widget.item.driverAssigned||id==null||v==null||_owner==null)return;
    setState(()=>_loading=true);
    try{
      final data=await _client.rpc('deligo_rider_driver_photo',params:{'p_assignment':id,'p_version':v})
        .timeout(const Duration(seconds:10));
      if(!mounted||g!=_generation||!_foreground||_client.auth.currentUser?.id!=_owner)return;
      if(data is! Map||data['result']!='ok'||data['photo'] is! String)return;
      final raw=data['photo'] as String;
      if(raw.length>220000)return;
      final bytes=base64Decode(raw.replaceAll(RegExp(r'\s'),''));
      if(bytes.length<33||bytes.length>160000)return;
      setState(()=>_image=MemoryImage(bytes));
    }catch(_){/* A missing photo never blocks the trip or the call button. */}
    finally{if(mounted&&g==_generation)setState(()=>_loading=false);}
  }
  @override void didUpdateWidget(covariant RiderDriverDetails old){
    super.didUpdateWidget(old);
    if(old.item.assignmentId!=widget.item.assignmentId||old.item.photoVersion!=widget.item.photoVersion||
       old.item.driverAssigned!=widget.item.driverAssigned)unawaited(_load());
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.inactive)return;
    _foreground=state==AppLifecycleState.resumed;
    if(_foreground){if(mounted)setState((){});unawaited(_load());}
    else if(mounted)setState(_clear);
  }
  @override void dispose(){_clear();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context){
    final item=widget.item;
    if(!item.driverAssigned||!_foreground)return const SizedBox.shrink();
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Stack(alignment:Alignment.center,children:[
        CircleAvatar(radius:28,backgroundColor:Colors.white,foregroundImage:_image,
          onForegroundImageError:_image==null?null:(_,__){},child:const Icon(Icons.person_outline,color:Color(0xFF075F54))),
        if(_loading)const SizedBox(width:56,height:56,child:CircularProgressIndicator(strokeWidth:2)),
      ]),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(item.driverName??tr('السائق المعيّن','Chauffeur assigné','Assigned driver'),
          style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
        if(item.ratingCount>0&&item.ratingAverage!=null)Text('★ ${item.ratingAverage!.toStringAsFixed(1)} (${item.ratingCount})',
          style:const TextStyle(color:Color(0xFF075F54),fontWeight:FontWeight.w700))
        else Text(tr('لا توجد تقييمات بعد','Aucune note','No ratings yet'),style:const TextStyle(fontSize:12)),
        if(item.vehicleModel!=null)...[
          const SizedBox(height:4),
          Text('${item.vehicleModel} · ${item.vehicleColor??"—"}'),
          Text(item.vehiclePlate??'—',textDirection:TextDirection.ltr,style:const TextStyle(fontWeight:FontWeight.w700)),
          Text(tr('بيانات السيارة من السائق، غير متحقّق منها.','Véhicule déclaré, non vérifié.','Driver-provided vehicle, unverified.'),style:const TextStyle(fontSize:11)),
        ],
      ])),
    ]);
  }
}

class TripRatingButton extends StatefulWidget{
  const TripRatingButton({super.key,required this.item,required this.language,required this.onChanged});
  final RiderHistoryItem item;final int language;final Future<void> Function() onChanged;
  @override State<TripRatingButton> createState()=>_TripRatingButtonState();
}
class _TripRatingButtonState extends State<TripRatingButton>{
  bool _busy=false;int? _localStars;String? _error;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  Future<void> _rate()async{
    if(_busy||widget.item.assignmentId==null||widget.item.status!=TestDispatchStatus.completed)return;
    final id=widget.item.assignmentId!,owner=Supabase.instance.client.auth.currentUser?.id;
    if(owner==null)return;
    setState(()=>_busy=true);
    try{
      int selected=0;
      final stars=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,change)=>AlertDialog(
        title:Text(tr('قيّم السائق','Noter le chauffeur','Rate the driver')),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          Wrap(alignment:WrapAlignment.center,children:[
            for(int i=1;i<=5;i++)IconButton(onPressed:()=>change(()=>selected=i),
              tooltip:'$i / 5',icon:Icon(i<=selected?Icons.star:Icons.star_border,color:Colors.amber.shade800)),
          ]),
          Text(tr('تقييم واحد بعد الرحلة، دون تعليق نصي.','Une note après la course, sans commentaire.','One rating after the trip, no text review.')),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('إلغاء','Annuler','Cancel'))),
          FilledButton(onPressed:selected==0?null:()=>Navigator.pop(ctx,selected),child:Text(tr('حفظ التقييم','Enregistrer','Save rating'))),
        ],
      )));
      if(!mounted||stars==null||Supabase.instance.client.auth.currentUser?.id!=owner)return;
      final result=await Supabase.instance.client.rpc('deligo_rider_rate_trip',params:{'p_assignment':id,'p_stars':stars})
        .timeout(const Duration(seconds:12));
      if(!mounted)return;
      if(result=='rated'){setState(()=>_localStars=stars);await widget.onChanged();}
      else if(result=='already_rated'){await widget.onChanged();}
      else throw const FormatException('rating');
    }catch(_){if(mounted)setState(()=>_error=tr('تعذر تأكيد التقييم. حدّث الطلبات.','Note non confirmée. Actualisez.','Rating unconfirmed. Refresh requests.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context){
    final stars=widget.item.myStars??_localStars;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(stars!=null)Text(tr('تقييمك: $stars / 5','Votre note : $stars / 5','Your rating: $stars / 5'),
        style:const TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF075F54)))
      else OutlinedButton.icon(onPressed:_busy?null:_rate,icon:const Icon(Icons.star_outline),
        label:Text(tr('قيّم السائق','Noter le chauffeur','Rate driver'))),
      if(_error!=null)Text(_error!,style:const TextStyle(color:Color(0xFF9C382C),fontSize:12)),
    ]);
  }
}
