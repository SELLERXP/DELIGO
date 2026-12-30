import 'package:flutter/material.dart';
import 'release_common.dart';
import 'deligo_vehicles.dart';

class VehicleAdminPanel extends StatefulWidget{
  const VehicleAdminPanel({super.key,required this.language});
  final int language;
  @override State<VehicleAdminPanel> createState()=>_VehicleAdminPanelState();
}
class _VehicleAdminPanelState extends State<VehicleAdminPanel>{
  bool _busy=true,_allowed=false;
  List<Map<String,dynamic>> _rows=[];
  String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(mounted)setState(()=>_busy=true);
    try{
      final d=releaseMap(await releaseRpc('deligo_vehicle_admin_list'));
      if(mounted)setState((){_allowed=d['allowed']==true;_rows=releaseRows(d['rows']);});
    }catch(_){if(mounted)setState((){_allowed=false;_rows=[];});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _review(Map<String,dynamic> row,bool approve)async{
    if(_busy)return;
    final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:Text(approve?tr('اعتماد المركبة؟','Valider le véhicule ?','Approve vehicle?'):tr('رفض التغيير؟','Refuser ?','Reject change?')),
      content:Text(vehicleName(widget.language,row['requested_code'])),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('رجوع','Retour','Back'))),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('تأكيد','Confirmer','Confirm')))]));
    if(!mounted||confirmed!=true||_busy)return;
    setState(()=>_busy=true);
    try{
      final r=await releaseRpc('deligo_vehicle_admin_review',{'p_driver':row['driver_id'],'p_revision':row['revision'],'p_approve':approve});
      if(mounted)releaseNotice(context,r=='updated'?tr('تم الحفظ','Enregistré','Saved'):r=='has_active'?tr('السائق في خدمة نشطة، حاول بعد انتهائها.','Chauffeur en service, réessayez après.','Driver has an active job; retry after completion.'):releaseError(widget.language,r));
    }catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));}
    finally{if(mounted)await _load();}
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(children:[Expanded(child:Text(tr('وسائل النقل','Parc de véhicules','Vehicle fleet'),style:Theme.of(context).textTheme.headlineSmall)),
      IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
    if(_busy)const LinearProgressIndicator(),
    if(!_allowed&&!_busy)Text(tr('تعذر قراءة القائمة','Liste indisponible','List unavailable')),
    if(_allowed&&_rows.isEmpty)Text(tr('لا توجد مركبات مسجلة','Aucun véhicule inscrit','No vehicles registered')),
    for(final row in _rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.directions_car_outlined),
        title:Text('${row['email']??''}'),subtitle:Text(vehicleName(widget.language,row['vehicle_code']))),
      if(row['requested_code']!=null)...[
        Text(tr('الطلب: ','Demande : ','Requested: ')+vehicleName(widget.language,row['requested_code'])),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          FilledButton(onPressed:_busy?null:()=>_review(row,true),child:Text(tr('اعتماد','Valider','Approve'))),
          OutlinedButton(onPressed:_busy?null:()=>_review(row,false),child:Text(tr('رفض','Refuser','Reject'))),
        ]),
      ],
    ]))),
  ]);
}
