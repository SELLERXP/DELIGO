import 'package:flutter/material.dart';
import 'release_common.dart';
import 'deligo_design.dart';
import 'deligo_vehicles.dart';

/// Informational vehicle compatibility. The server still decides dispatch,
/// allowance, service approval and availability on every request.
bool marketVehicleCompatible(String? vehicle,String service){
  if(vehicle==null)return false;
  const passenger={'car','comfort_car','premium_car','minivan','minibus'};
  const two={'bicycle','electric_bicycle','motorcycle','electric_motorcycle','scooter'};
  const smallCar={'car','comfort_car','premium_car','minivan'};
  const cargo={'pickup','cargo_van','light_truck','medium_truck','heavy_truck'};
  return switch(service){
    'ride'||'intercity'=>passenger.contains(vehicle),
    'food'=>two.contains(vehicle)||smallCar.contains(vehicle)||vehicle=='cargo_van',
    'parcel'||'errands'=>two.contains(vehicle)||smallCar.contains(vehicle)||cargo.contains(vehicle),
    _=>false,
  };
}
class DriverMarketHome extends StatefulWidget{
  const DriverMarketHome({super.key,required this.language,required this.available,required this.busy,
    required this.onAvailability,required this.onVehicle,required this.onServices,required this.onErrands,required this.onRequests});
  final int language;
  final bool available,busy;
  final VoidCallback onAvailability,onVehicle,onServices,onErrands,onRequests;
  @override State<DriverMarketHome> createState()=>_DriverMarketHomeState();
}
class _DriverMarketHomeState extends State<DriverMarketHome>{
  String? _vehicle;
  Map<String,dynamic>? _errands;
  bool _loading=true,_verified=false,_specialEnabled=false;
  String t(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(mounted)setState(()=>_loading=true);
    try{
      final vehicle=releaseMap(await releaseRpc('deligo_vehicle_self'));
      if(mounted)setState((){_verified=vehicle['allowed']==true;_vehicle=vehicle['vehicle_code'] as String?;});
    }catch(_){if(mounted)setState((){_verified=false;_vehicle=null;});}
    try{
      final cat=releaseMap(await releaseRpc('deligo_special_catalog'));
      final rows=releaseRows(cat['services']);
      if(mounted)setState((){
        _specialEnabled=cat['allowed']==true&&cat['enabled']==true;
        _errands=null;
        for(final row in rows){if(row['code']=='errands')_errands=row;}
      });
    }catch(_){if(mounted)setState((){_errands=null;_specialEnabled=false;});}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Widget _row(String asset,String title,String subtitle,String status,IconData icon,VoidCallback action,bool eligible)=>Padding(
    padding:const EdgeInsets.only(bottom:8),child:Material(color:const Color(0xFF172538),borderRadius:BorderRadius.circular(18),child:InkWell(
      onTap:action,borderRadius:BorderRadius.circular(18),child:Padding(padding:const EdgeInsets.all(11),child:Row(children:[
        if(asset.isNotEmpty)Image.asset('assets/deligo_launch/$asset.png',width:72,height:62,fit:BoxFit.contain,errorBuilder:(_,error,stack)=>Icon(icon,color:deligoEmerald,size:32))
        else SizedBox(width:72,height:62,child:Icon(icon,color:deligoEmerald,size:40)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(title,style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w800)),
          Text(subtitle,style:const TextStyle(color:Color(0xFFCAD5E3),fontSize:12),maxLines:2,overflow:TextOverflow.ellipsis),
          const SizedBox(height:5),Text(status,style:TextStyle(color:eligible?deligoEmerald:const Color(0xFFCAD5E3),fontWeight:FontWeight.w700,fontSize:11)),
        ])),Icon(eligible?Icons.check_circle_outline:Icons.chevron_right,color:eligible?deligoEmerald:Colors.white70,size:23),
      ])))));
  Widget _base(String code,String asset,String title,String subtitle,IconData icon){
    final match=_verified&&marketVehicleCompatible(_vehicle,code);
    return _row(asset,title,subtitle,_loading?t('جارٍ التحقق','Vérification','Checking'):
      !_verified||_vehicle==null?t('راجع المركبة المعتمدة','Vérifiez le véhicule','Check approved vehicle'):
      match?t('متوافق مع المركبة','Véhicule compatible','Compatible vehicle'):t('المركبة غير متوافقة','Véhicule non compatible','Incompatible vehicle'),
      icon,widget.onVehicle,match);
  }
  @override Widget build(BuildContext context){
    final errands=_specialEnabled&&_errands?['enabled']==true;
    final eligible=errands&&_errands?['opted_in']==true&&_errands?['approved']==true;
    return ListView(padding:const EdgeInsets.fromLTRB(14,9,14,24),children:[
      Text(t('خدماتي','Mes services','My services'),style:const TextStyle(fontSize:28,fontWeight:FontWeight.w800,color:Colors.white)),
      Text(t('تحدد المركبة المعتمدة والإدارة أهليتك.','Votre véhicule agréé et le gestionnaire définissent vos services.','Your approved vehicle and admin determine eligibility.'),
        style:const TextStyle(color:Color(0xFFCAD5E3))),
      const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(
        color:const Color(0xFF172538),borderRadius:BorderRadius.circular(16)),
        child:Row(children:[
          Icon(widget.available?Icons.wifi_tethering:Icons.wifi_tethering_off,color:widget.available?deligoEmerald:Colors.white70),
          const SizedBox(width:10),Expanded(child:Text(widget.available?t('متصل — تستقبل الطلبات المؤهلة','En ligne — courses éligibles','Online — eligible requests'):
            t('غير متصل — لن تستقبل طلبات جديدة','Hors ligne — pas de nouvelles demandes','Offline — no new requests'),
            style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))),
          Switch(value:widget.available,onChanged:widget.busy?null:(_)=>widget.onAvailability()),
        ])),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:Text(t('المركبة: ','Véhicule : ','Vehicle: ')+vehicleName(widget.language,_vehicle),
          style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))),
        IconButton(onPressed:_loading?null:_load,tooltip:t('تحديث','Actualiser','Refresh'),icon:const Icon(Icons.refresh,color:deligoEmerald)),
      ]),
      if(_loading)const LinearProgressIndicator(),
      _base('ride','ride',t('تنقل','Course','Ride'),t('نقل الركاب','Transport de passagers','Passenger transport'),Icons.directions_car),
      _base('food','food',t('وجبات','Repas','Food'),t('توصيل الطعام','Livraison de repas','Food delivery'),Icons.restaurant),
      _base('parcel','parcel',t('طرود','Colis','Parcel'),t('توصيل الطرود','Livraison de colis','Parcel delivery'),Icons.inventory_2),
      _base('intercity','interwilaya',t('بين الولايات','Interwilaya','Intercity'),t('رحلات بين المدن','Trajets interwilayas','Intercity rides'),Icons.airport_shuttle),
      _row('',t('مشتريات','Courses','Errands'),t('شراء وتوصيل','Achats et livraisons','Shopping & delivery'),
        _loading?t('جارٍ التحقق','Vérification','Checking'):!errands?t('غير مفعلة أو غير متاحة','Service indisponible','Unavailable'):
          eligible?t('معتمد','Agréé','Approved'):t('إدارة طلب الانضمام','Gérer la demande','Manage application'),
        Icons.shopping_bag_outlined,widget.onErrands,eligible),
      OutlinedButton(onPressed:widget.onServices,style:OutlinedButton.styleFrom(foregroundColor:deligoEmerald,side:const BorderSide(color:Color(0xFF52647A))),
        child:Text(t('جميع الخدمات والأهلية','Tous les services et agréments','All services and eligibility'))),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:widget.busy?null:widget.onAvailability,icon:Icon(widget.available?Icons.pause_circle_outline:Icons.play_circle_outline),
        label:Text(widget.available?t('إيقاف التوفر','Passer hors ligne','Go offline'):t('بدء التوفر','Passer en ligne','Go online'))),
      const SizedBox(height:8),
      TextButton(onPressed:widget.onRequests,style:TextButton.styleFrom(foregroundColor:deligoEmerald),
        child:Text(t('الطلبات والخريطة','Courses et carte','Requests and map'))),
    ]);
  }
}
