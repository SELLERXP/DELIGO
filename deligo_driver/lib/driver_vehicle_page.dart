import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'release_common.dart';
import 'deligo_vehicles.dart';

class DriverVehiclePage extends StatefulWidget {
  const DriverVehiclePage({super.key,required this.language});
  final int language;
  @override State<DriverVehiclePage> createState()=>_DriverVehiclePageState();
}
class _DriverVehiclePageState extends State<DriverVehiclePage>{
  Map<String,dynamic> _data={};
  String? _selection;
  bool _busy=true;
  String? _loadError;
  String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  @override void initState(){super.initState();_reload();}
  Future<void> _reload()async{
    if(mounted)setState((){_busy=true;_loadError=null;});
    try{
      final d=releaseMap(await releaseRpc('deligo_vehicle_self'));
      if(mounted)setState(()=>_data=d);
    }on PostgrestException catch(error){if(mounted)setState((){_data={};_loadError=vehicleBackendMessage(widget.language,error.code);});}
    catch(_){if(mounted)setState((){_data={};_loadError=vehicleBackendMessage(widget.language,null);});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _request()async{
    final code=_selection;
    if(_busy||code==null||code==_data['vehicle_code']||code==_data['requested_code'])return;
    setState(()=>_busy=true);
    try{
      final r=await releaseRpc('deligo_vehicle_request',{'p_code':code});
      if(mounted){
        releaseNotice(context,r=='updated'?tr('أرسل الطلب للمراجعة','Demande envoyée','Request submitted'):releaseError(widget.language,r));
        if(r=='updated')setState(()=>_selection=null);
      }
    }on PostgrestException catch(error){if(mounted)releaseNotice(context,vehicleBackendMessage(widget.language,error.code));}
    catch(_){if(mounted)releaseNotice(context,vehicleBackendMessage(widget.language,null));}
    finally{if(mounted)await _reload();}
  }
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,
    child:Scaffold(appBar:AppBar(title:Text(tr('مركبتي','Mon véhicule','My vehicle')),
      actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_loadError!=null)Text(_loadError!),
        if(_data['allowed']==true)...[
          Card(child:ListTile(leading:const Icon(Icons.verified_outlined),
            title:Text(tr('المركبة المعتمدة','Véhicule approuvé','Approved vehicle')),
            subtitle:Text(vehicleName(widget.language,_data['vehicle_code'])))),
          if(_data['requested_code']!=null)Card(child:ListTile(leading:const Icon(Icons.hourglass_top),
            title:Text(tr('في انتظار المراجعة','En attente','Pending review')),
            subtitle:Text(vehicleName(widget.language,_data['requested_code'])))),
          const SizedBox(height:16),
          Text(tr('اختر مركبة لإرسال طلب اعتمادها. لن تتغير أهليتك الحالية حتى يراجع المدير الطلب.',
            'Demandez un changement de véhicule. Votre admissibilité actuelle reste inchangée jusqu’à validation.',
            'Request a vehicle change. Current eligibility stays unchanged until admin review.')),
          const SizedBox(height:12),
          DeligoVehiclePicker(language:widget.language,value:_selection,onChanged:_busy?null:(v)=>setState(()=>_selection=v)),
          if(_selection!=null&&(_selection==_data['vehicle_code']||_selection==_data['requested_code']))
            Text(tr('هذه المركبة معتمدة بالفعل أو قيد المراجعة. اختر نوعًا آخر.','Ce véhicule est déjà approuvé ou en cours de validation.','This vehicle is already approved or awaiting review.')),
          const SizedBox(height:12),
          FilledButton(onPressed:_busy||_selection==null||_selection==_data['vehicle_code']||_selection==_data['requested_code']?null:_request,child:Text(tr('إرسال للمراجعة','Envoyer','Submit for review'))),
        ]else if(!_busy)OutlinedButton(onPressed:_reload,child:Text(tr('تعذر التحقق — أعد المحاولة','Accès indisponible — réessayer','Access unavailable — retry'))),
      ]))),
  );
}
