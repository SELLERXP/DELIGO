import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'release_common.dart';
import 'package:latlong2/latlong.dart';
import 'ride_map.dart';
import 'deligo_service_location.dart';
import 'deligo_design.dart';

String specialName(int l,String code)=>switch(code){
 'tow'=>releaseText(l,'مساعدة السيارات (ديباناج)','Dépannage auto','Roadside assistance'),
 'errands'=>releaseText(l,'اقضِ حاجتي والمشتريات','Courses & achats','Errands & shopping'),
 'airport'=>releaseText(l,'النقل إلى المطار','Transfert aéroport','Airport transfer'),
 'hourly'=>releaseText(l,'سيارة بالساعة','Voiture à l’heure','Hourly car'),
 'business'=>releaseText(l,'خدمات الشركات','Services entreprises','Business delivery'),
 'moving'=>releaseText(l,'نقل الأثاث','Déménagement','Furniture moving'),
 'boat'=>releaseText(l,'النقل البحري بالقارب','Transport en bateau','Boat transport'),
 'documents'=>releaseText(l,'توصيل الوثائق','Livraison documents','Document delivery'),
 _=>code
};
IconData specialIcon(String code)=>switch(code){'boat'=>Icons.directions_boat_outlined,'tow'=>Icons.build_circle_outlined,'errands'=>Icons.shopping_bag_outlined,'airport'=>Icons.flight_takeoff,'hourly'=>Icons.schedule,'business'=>Icons.business_center_outlined,'moving'=>Icons.local_shipping_outlined,_=>Icons.description_outlined};
String specialStatus(int l,String code)=>switch(code){
 'submitted'=>releaseText(l,'بانتظار عرض السعر','En attente du devis','Awaiting quote'),
 'quoted'=>releaseText(l,'عرض سعر','Devis','Quoted'),
 'confirmed'=>releaseText(l,'مؤكد، بانتظار سائق','Confirmé, en attente','Confirmed, awaiting driver'),
 'assigned'=>releaseText(l,'تم تعيين سائق','Chauffeur assigné','Assigned'),
 'accepted'=>releaseText(l,'مقبول','Accepté','Accepted'),
 'in_progress'=>releaseText(l,'قيد التنفيذ','En cours','In progress'),
 'completed'=>releaseText(l,'مكتمل','Terminé','Completed'),
 'cancelled'=>releaseText(l,'ملغى','Annulé','Cancelled'),
 'rejected'=>releaseText(l,'مرفوض','Refusé','Rejected'),
 _=>code
};
/// Same public entry point as stage 31, now with a live service catalogue.
/// Prices, enabled flags and approval are still controlled by the server.
class SpecialServicesButton extends StatefulWidget {
  const SpecialServicesButton({super.key,required this.language,required this.role});
  final int language;
  final String role;
  @override State<SpecialServicesButton> createState()=>_SpecialServicesButtonState();
}
class _SpecialServicesButtonState extends State<SpecialServicesButton> {
  static const _codes=['tow','errands','airport','hourly','business','moving','documents'];
  Map<String,dynamic> _catalog={};
  bool _loading=true,_failed=false;
  int _generation=0;
  String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  @override void initState(){super.initState();_refresh();}
  @override void didUpdateWidget(covariant SpecialServicesButton old){
    super.didUpdateWidget(old);
    if(old.role!=widget.role)_refresh();
  }
  Future<void> _refresh() async {
    final generation=++_generation;
    if(mounted)setState((){_loading=true;_failed=false;});
    try{
      final response=releaseMap(await releaseRpc('deligo_special_catalog'));
      if(!mounted||generation!=_generation)return;
      if(response['allowed']!=true)throw StateError('not_allowed');
      setState(()=>_catalog=response);
    }catch(_){
      if(mounted&&generation==_generation)setState((){_failed=true;_catalog={};});
    }finally{
      if(mounted&&generation==_generation)setState(()=>_loading=false);
    }
  }
  Future<void> _open([String? code])async{
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>
      SpecialServicesPage(language:widget.language,role:widget.role,initialCode:code)));
    if(mounted)await _refresh();
  }
  @override Widget build(BuildContext context){
    final byCode={for(final s in releaseRows(_catalog['services'])) '${s['code']}':s};
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text(tr('خدمات إضافية','Autres services','More services'),
          style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))),
        IconButton(onPressed:_loading?null:_refresh,tooltip:tr('تحديث الخدمات','Actualiser','Refresh services'),
          icon:const Icon(Icons.refresh)),
      ]),
      if(_loading)const LinearProgressIndicator(),
      if(_failed)Text(tr('تعذر تحميل حالة الخدمات، تحقق من الاتصال أو إعدادات الإدارة.',
        'Statut des services indisponible. Vérifiez la connexion ou les réglages.',
        'Service status unavailable. Check connection or admin settings.')),
      LayoutBuilder(builder:(context,constraints){
        final width=constraints.maxWidth;
        final columns=width>=640?3:width>=300?2:1;
        final cardWidth=(width-8*(columns-1))/columns;
        return Wrap(spacing:8,runSpacing:8,children:[
          for(final code in _codes)
            SizedBox(width:cardWidth,child:_card(code,byCode[code])),
        ]);
      }),
      const SizedBox(height:8),
      OutlinedButton.icon(onPressed:()=>_open(),icon:const Icon(Icons.receipt_long_outlined),
        label:Text(widget.role=='driver'?tr('طلبات الخدمات وأهليتي','Demandes et agréments','Service jobs and eligibility'):
          tr('طلباتي للخدمات الإضافية','Mes demandes de services','My service requests'))),
    ]);
  }
  Widget _card(String code,Map<String,dynamic>? service){
    final available=service!=null&&_catalog['enabled']==true&&service['enabled']==true;
    final opted=service?['opted_in']==true;
    final approved=service?['approved']==true;
    final status=_loading?tr('جارٍ التحديث','Actualisation','Refreshing'):
      service==null?tr('الحالة غير متاحة','Statut inconnu','Status unavailable'):
      !available?tr('غير مفعلة','Inactive','Disabled'):
      widget.role=='driver'?(approved&&opted?tr('مؤهل','Agréé','Eligible'):
        opted?tr('بانتظار الاعتماد','En attente d’agrément','Awaiting approval'):
        tr('طلب الانضمام','Demander l’accès','Request access')):
      tr('متاحة','Disponible','Available');
    return Card(margin:EdgeInsets.zero,clipBehavior:Clip.antiAlias,
      color:available?const Color(0xFF075443):null,
      child:InkWell(onTap:()=>_open(code),child:Padding(padding:const EdgeInsets.all(12),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Icon(specialIcon(code),size:27,color:available?Colors.white:deligoGreen),
          const SizedBox(height:7),
          Text(specialName(widget.language,code),maxLines:2,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontWeight:FontWeight.w800,color:available?Colors.white:null)),
          const SizedBox(height:5),
          Text(status,maxLines:2,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:12,color:available?Colors.white70:Colors.grey.shade700)),
        ]))));
  }
}
class SpecialServicesPage extends StatefulWidget{
 const SpecialServicesPage({super.key,required this.language,required this.role,this.initialCode,this.showRequests=false});final int language;final String role;final String? initialCode;final bool showRequests;
 @override State<SpecialServicesPage> createState()=>_SpecialServicesPageState();
}
class _SpecialServicesPageState extends State<SpecialServicesPage>{
 bool _showJobs=false;
 Map<String,dynamic> _cat={},_feed={};bool _busy=true,_failed=false;int _days=7;List<Map<String,dynamic>> _report=[];
 bool get admin=>widget.role=='admin';bool get driver=>widget.role=='driver';bool get rider=>widget.role=='rider';
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 Timer? _poll;
 @override void initState(){
   super.initState();_showJobs=widget.showRequests;_load();
   _poll=Timer.periodic(const Duration(seconds:20),(_){
     if(!mounted||_busy||ModalRoute.of(context)?.isCurrent!=true)return;
     final state=WidgetsBinding.instance.lifecycleState;
     if(state==null||state==AppLifecycleState.resumed)unawaited(_load());
   });
 }
 @override void dispose(){_poll?.cancel();super.dispose();}
 Future<void> _load()async{
 if(mounted)setState((){_busy=true;_failed=false;});
 try{final c=releaseMap(await releaseRpc('deligo_special_catalog'));final f=releaseMap(await releaseRpc('deligo_special_feed',{'p_role':widget.role}));
 if(mounted)setState((){_cat=c;_feed=f;});}
 catch(_){if(mounted)setState(()=>_failed=true);}finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _run(String rpc,Map<String,dynamic> params)async{
 if(_busy)return;setState(()=>_busy=true);
 try{final r=await releaseRpc(rpc,params);if(!mounted)return;
 if(r=='updated'){releaseNotice(context,tr('تم التأكيد','Confirmé','Confirmed'));await _load();}
 else releaseNotice(context,releaseError(widget.language,r));
 }catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _action(Map<String,dynamic> j,String action,{int? price,String? driverId})=>_run('deligo_special_action',{'p_id':j['id'],'p_expected':j['revision'],'p_action':action,'p_price':price,'p_driver':driverId});
 Future<void> _confirmAction(Map<String,dynamic> j,String action,String title)async{
 final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:Text(tr('هل تريد تأكيد هذا الإجراء التجريبي؟','Confirmer cette action de test ?','Confirm this test action?')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('رجوع','Retour','Back'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('تأكيد','Confirmer','Confirm')))]));
 if(ok==true&&mounted)await _action(j,action);
 }
 Future<void> _quote(Map<String,dynamic> j)async{
 final controller=TextEditingController(text:j['price_dzd']?.toString()??'');
 final p=await showDialog<int>(context:context,builder:(c)=>AlertDialog(title:Text(tr('عرض سعر بالدينار','Devis en DZD','Quote in DZD')),content:TextField(controller:controller,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'DZD')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:Text(tr('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:(){final v=int.tryParse(controller.text);if(v!=null&&v>=0&&v<=500000)Navigator.pop(c,v);},child:Text(tr('إرسال العرض','Envoyer le devis','Send quote')))]));
 controller.dispose();if(p!=null&&mounted)await _action(j,'quote',price:p);
 }
 Future<void> _driverList(String code,{Map<String,dynamic>? job})async{
 if(_busy)return;setState(()=>_busy=true);
 List<Map<String,dynamic>> drivers=[];
 try{final r=releaseMap(await releaseRpc('deligo_special_admin_drivers',{'p_code':code}));if(r['allowed']!=true)throw StateError('denied');drivers=releaseRows(r['drivers']);}
 catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));return;}
 finally{if(mounted)setState(()=>_busy=false);}
 if(!mounted)return;
 if(job!=null)drivers=drivers.where((d)=>d['approved']==true&&d['opted_in']==true&&d['available']==true&&d['idle']==true).toList();
 final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(c)=>AlertDialog(title:Text(job==null?tr('اعتماد السائقين للخدمة','Agréer les chauffeurs','Approve drivers'):tr('اختيار سائق مؤهل','Choisir un chauffeur','Choose eligible driver')),content:SizedBox(width:460,child:drivers.isEmpty?Text(tr('لا يوجد سائق مؤهل في القائمة.','Aucun chauffeur éligible.','No eligible driver in the list.')):ListView(shrinkWrap:true,children:[for(final d in drivers)ListTile(title:Text('${d['email']??''}'),subtitle:Text(d['approved']==true?tr('معتمد','Agréé','Approved'):tr('غير معتمد','Non agréé','Not approved')),trailing:Icon(job==null?(d['approved']==true?Icons.remove_circle_outline:Icons.verified_outlined):Icons.arrow_forward),onTap:()=>Navigator.pop(c,d))])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:Text(tr('إغلاق','Fermer','Close')))]));
 if(selected==null||!mounted)return;
 if(job==null)await _run('deligo_special_admin_approve',{'p_driver':selected['id'],'p_code':code,'p_approved':selected['approved']!=true});
 else await _action(job,'assign',driverId:selected['id'].toString());
 }
 Future<void> _settings(Map<String,dynamic> s)async{
 final min=TextEditingController(text:'${s['minimum_dzd']}'),commission=TextEditingController(text:'${s['commission_pct']}');bool enabled=s['enabled']==true;
 final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,set)=>AlertDialog(title:Text(specialName(widget.language,'${s['code']}')),content:Column(mainAxisSize:MainAxisSize.min,children:[
 SwitchListTile(value:enabled,onChanged:(v)=>set(()=>enabled=v),title:Text(tr('تفعيل الخدمة','Activer','Enable'))),
 TextField(controller:min,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:tr('الحد الأدنى DZD','Minimum DZD','Minimum DZD'))),
 TextField(controller:commission,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:tr('العمولة %','Commission %','Commission %'))),
 ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('حفظ','Enregistrer','Save')))])));
 final m=int.tryParse(min.text),p=int.tryParse(commission.text);min.dispose();commission.dispose();
 if(ok==true&&mounted)await _run('deligo_special_service_save',{'p_code':s['code'],'p_expected':s['revision'],'p_enabled':enabled,'p_min':m,'p_commission':p});
 }
 Future<void> _loadReport()async{
 if(_busy)return;setState(()=>_busy=true);
 try{final r=releaseMap(await releaseRpc('deligo_special_report',{'p_days':_days}));if(r['allowed']!=true)throw StateError('denied');if(mounted)setState(()=>_report=releaseRows(r['rows']));}
 catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 Widget _service(Map<String,dynamic> s){
 final code='${s['code']}',enabled=s['enabled']==true;final active=_cat['enabled']==true&&enabled;
 return Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 ListTile(leading:CircleAvatar(backgroundColor:const Color(0xFFE2ECE8),foregroundColor:deligoGreen,child:Icon(specialIcon(code))),title:Text(specialName(widget.language,code),style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text(admin?'Min. ${s['minimum_dzd']} DZD · ${s['commission_pct']}%':driver?(s['approved']==true?tr('مؤهل','Agréé','Approved'):tr('بحاجة إلى اعتماد','Agrément requis','Approval required')):tr('عرض سعر قبل التأكيد','Devis avant confirmation','Quote before confirmation'))),
 if(rider)FilledButton(onPressed:_busy||!active?null:()async{final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>_SpecialRequest(language:widget.language,code:code));if(ok==true&&mounted)await _load();},child:Text(active?tr('طلب عرض سعر','Demander un devis','Request a quote'):tr('غير متاحة','Indisponible','Unavailable'))),
 if(driver)SwitchListTile(value:s['opted_in']==true,onChanged:(_busy||(s['vehicle_eligible']==false&&s['opted_in']!=true))||(!active&&s['opted_in']!=true)?null:(v)=>_run('deligo_special_driver_opt',{'p_code':code,'p_opt':v}),title:Text(s['vehicle_eligible']==false?tr('غير مناسب لمركبتك','Incompatible avec votre véhicule','Not compatible with your vehicle'):tr('أرغب بالعمل في هذه الخدمة','Je souhaite proposer ce service','Offer this service'))),
 if(admin)Wrap(spacing:8,runSpacing:8,children:[OutlinedButton(onPressed:_busy?null:()=>_settings(s),child:Text(enabled?tr('مفعلة — تعديل','Active — modifier','Enabled — edit'):tr('معطلة — تعديل','Inactive — modifier','Disabled — edit'))),OutlinedButton(onPressed:_busy?null:()=>_driverList(code),child:Text(tr('السائقون المؤهلون','Agrément chauffeurs','Driver approval')))]),
 ])));
 }
 Widget _job(Map<String,dynamic> j){
 final state='${j['status']}',code='${j['code']}';final actions=<Widget>[];
 void add(String a,String label){actions.add(OutlinedButton(onPressed:_busy?null:()=>_confirmAction(j,a,label),child:Text(label)));}
 if(admin&&['submitted','quoted'].contains(state))actions.add(FilledButton(onPressed:_busy?null:()=>_quote(j),child:Text(tr('عرض السعر','Devis','Quote'))));
 if(admin&&state=='confirmed')actions.add(FilledButton(onPressed:_busy?null:()=>_driverList(code,job:j),child:Text(tr('تعيين سائق','Assigner','Assign driver'))));
 if(rider&&state=='quoted')add('confirm',tr('قبول السعر ${j['price_dzd']} DZD','Accepter ${j['price_dzd']} DZD','Accept ${j['price_dzd']} DZD'));
 if(driver&&state=='assigned')add('accept',tr('قبول التكليف','Accepter','Accept assignment'));
 if((admin||driver)&&['assigned','accepted'].contains(state))add('release',tr('إرجاع للتوزيع','Libérer','Release assignment'));
 if(driver&&state=='accepted')add('start',tr('بدء الخدمة','Démarrer','Start service'));
 if(driver&&state=='in_progress')add('complete',tr('إكمال الخدمة','Terminer','Complete'));
 if((admin||rider)&&['submitted','quoted','confirmed','assigned','accepted'].contains(state))add('cancel',tr('إلغاء','Annuler','Cancel'));
 if(admin&&state=='submitted')add('reject',tr('رفض','Refuser','Reject'));
 return Card(child:ExpansionTile(
 leading:Icon(specialIcon(code),color:deligoGreen),title:Text(specialName(widget.language,code),style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('${specialStatus(widget.language,state)}${j['price_dzd']==null?'':' · ${j['price_dzd']} DZD'}'),
 childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),expandedCrossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(tr('الانطلاق: ${j['pickup']}','Départ : ${j['pickup']}','Pickup: ${j['pickup']}')),
 Text(tr('الوجهة: ${j['destination']}','Destination : ${j['destination']}','Destination: ${j['destination']}')),
 Text('${j['details']}'),Text(tr('الكمية: ${j['quantity']}','Quantité : ${j['quantity']}','Quantity: ${j['quantity']}')),
 if(j['scheduled_at']!=null)Text(DateTime.tryParse('${j['scheduled_at']}')?.toLocal().toString()??''),
 if(state=='quoted'&&j['quote_expires']!=null)Text(tr('صلاحية العرض: ','Validité : ','Quote expires: ')+(DateTime.tryParse('${j['quote_expires']}')?.toLocal().toString()??'')),
 if(driver&&j['driver_net_dzd']!=null)Text(tr('الحصة المقدرة: ${j['driver_net_dzd']} DZD','Part estimée : ${j['driver_net_dzd']} DZD','Estimated share: ${j['driver_net_dzd']} DZD')),
 const SizedBox(height:10),Wrap(spacing:8,runSpacing:8,children:actions),
 ]));
 }
 @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(appBar:AppBar(title:Text(widget.initialCode==null?tr('خدمات إضافية','Autres services','More services'):specialName(widget.language,widget.initialCode!)),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),child:RefreshIndicator(onRefresh:_load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
 if(_busy)const LinearProgressIndicator(),
 Card(child:Padding(padding:const EdgeInsets.all(8),child:Wrap(spacing:8,runSpacing:8,children:[
   ChoiceChip(label:Text(tr('الخدمات','Services','Services')),selected:!_showJobs,onSelected:(_)=>setState(()=>_showJobs=false)),
   ChoiceChip(label:Text(tr('الطلبات','Demandes','Requests')),selected:_showJobs,onSelected:(_)=>setState(()=>_showJobs=true)),
 ]))),
 if(!_showJobs)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(tr('اختر الخدمة المناسبة. يحدد المدير السعر قبل التأكيد.','Choisissez un service. Devis avant confirmation.','Choose a service. A quote is provided before confirmation.'))),
 if(_failed||(!_busy&&(_cat['allowed']!=true||_feed['allowed']!=true)))Padding(padding:const EdgeInsets.all(12),child:Text(releaseError(widget.language,null))),
 if(!_showJobs&&_cat['allowed']==true)...[
 if(_cat['enabled']!=true)Padding(padding:const EdgeInsets.all(8),child:Text(tr('الخدمات الجديدة معطلة من الإدارة.','Nouveaux services désactivés.','New services disabled by admin.'))),
 for(final section in const [
   ['airport','hourly'],['errands','documents','business','moving'],['tow'],['boat']
 ])...[
   if(releaseRows(_cat['services']).any((s)=>section.contains(s['code'])&&(!rider||s['enabled']==true)&&(widget.initialCode==null||s['code']==widget.initialCode)))...[
     const SizedBox(height:12),
     Text(section.first=='airport'?tr('التنقل','Mobilité','Mobility'):section.first=='errands'?tr('التوصيل والشحن','Livraison et fret','Delivery & freight'):section.first=='tow'?tr('المساعدة على الطريق','Assistance routière','Roadside assistance'):tr('النقل البحري','Transport maritime','Marine transport'),style:Theme.of(context).textTheme.titleMedium),
     for(final s in releaseRows(_cat['services']).where((s)=>section.contains(s['code'])&&(!rider||s['enabled']==true)&&(widget.initialCode==null||s['code']==widget.initialCode)))_service(s),
   ],
 ],
 ],
 if(_showJobs&&_feed['allowed']==true)...[
 const SizedBox(height:20),Text(tr('الطلبات','Demandes','Requests'),style:Theme.of(context).textTheme.titleLarge),
 if(releaseRows(_feed['jobs']).where((j)=>widget.initialCode==null||j['code']==widget.initialCode).isEmpty)Text(tr('لا توجد طلبات.','Aucune demande.','No requests.')),
 for(final j in releaseRows(_feed['jobs']).where((j)=>widget.initialCode==null||j['code']==widget.initialCode))_job(j),
 ],
 if(_showJobs&&(admin||driver))...[
 const Divider(),Text(tr('تقرير تقديري','Rapport estimatif','Estimated report'),style:Theme.of(context).textTheme.titleLarge),
 Row(children:[DropdownButton<int>(value:_days,items:[for(final d in [1,7,30,90])DropdownMenuItem(value:d,child:Text('$d'))],onChanged:_busy?null:(v){if(v!=null)setState((){_days=v;_report=[];});}),Text(tr(' أيام',' jours',' days')),const Spacer(),OutlinedButton(onPressed:_busy?null:_loadReport,child:Text(tr('عرض','Afficher','View')))]),
 for(final r in _report)ListTile(title:Text(specialName(widget.language,'${r['code']}')),subtitle:Text(tr('مكتمل ${r['completed']} · الحصة ${r['driver_net_dzd']} DZD','Terminés ${r['completed']} · part ${r['driver_net_dzd']} DZD','Completed ${r['completed']} · share ${r['driver_net_dzd']} DZD'))),
 if(_report.isNotEmpty)OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:['service,completed,cancelled,total_dzd,commission_dzd,driver_net_dzd',for(final r in _report) ['code','completed','cancelled','total_dzd','commission_dzd','driver_net_dzd'].map((k)=>r[k]?.toString()??'').join(',')].join('\n')));if(mounted)releaseNotice(context,tr('تم نسخ CSV','CSV copié','CSV copied'));},icon:const Icon(Icons.copy),label:Text(tr('نسخ CSV','Copier CSV','Copy CSV'))),
 ],
 ]))))));
}
class _SpecialRequest extends StatefulWidget{
 const _SpecialRequest({required this.language,required this.code});final int language;final String code;
 @override State<_SpecialRequest> createState()=>_SpecialRequestState();
}
class _SpecialRequestState extends State<_SpecialRequest>{
 final pickup=TextEditingController(),destination=TextEditingController(),details=TextEditingController(),qty=TextEditingController(text:'1');
 late final String id=releaseUuid();DateTime? when;bool busy=false,locked=false;String message='';List<Map<String,dynamic>> addresses=[];
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 @override void initState(){super.initState();_addresses();}
 Future<void> _addresses()async{try{final r=releaseMap(await releaseRpc('deligo_release_account'));if(mounted)setState(()=>addresses=releaseRows(r['addresses']));}catch(_){}}
 @override void dispose(){pickup.dispose();destination.dispose();details.dispose();qty.dispose();super.dispose();}
 Future<void> _pickLocations()async{
   final selected=await Navigator.of(context).push<Map<String,String>>(MaterialPageRoute(
     builder:(_)=>_SpecialMapPicker(language:widget.language)));
   if(!mounted||selected==null||locked)return;
   setState((){
     if(selected['pickup']!=null)pickup.text=selected['pickup']!;
     if(selected['destination']!=null)destination.text=selected['destination']!;
   });
 }
 Future<void> _date()async{
 final now=DateTime.now();final date=await showDatePicker(context:context,initialDate:now,firstDate:now,lastDate:now.add(const Duration(days:29)));
 if(date==null||!mounted)return;final time=await showTimePicker(context:context,initialTime:TimeOfDay.now());if(time==null||!mounted)return;
 setState(()=>when=DateTime(date.year,date.month,date.day,time.hour,time.minute));
 }
 Future<void> _submit()async{
 if(busy)return;
 final n=int.tryParse(qty.text);if(pickup.text.trim().length<3||destination.text.trim().length<3||details.text.trim().length<3||n==null||n<1||n>100){setState(()=>message=releaseError(widget.language,'invalid_values'));return;}
 setState((){busy=true;locked=true;message='';});
 try{final r=await releaseRpc('deligo_special_submit',{'p_client':id,'p_code':widget.code,'p_pickup':pickup.text.trim(),'p_destination':destination.text.trim(),'p_details':details.text.trim(),'p_qty':n,'p_when':when?.toUtc().toIso8601String()});
 if(!mounted)return;if(r=='updated'){Navigator.pop(context,true);}else{setState((){locked=r=='version_changed';message=releaseError(widget.language,r);});}}
 catch(_){if(mounted)setState(()=>message=tr('لم يؤكد الخادم النتيجة. أعد المحاولة بنفس البيانات ثم حدّث القائمة.','Résultat non confirmé. Réessayez avec les mêmes données puis actualisez.','Result unconfirmed. Retry the same data, then refresh.'));}
 finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:Text(specialName(widget.language,widget.code)),content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 Text(widget.code=='boat'?tr('تجربة طلب نقل بحري بين نقطتي رسو. السعر والتعيين يدويان؛ لا ملاحة بحرية أو دفع حقيقي.','Demande maritime de test entre deux points d’embarquement. Devis manuel, sans navigation ni paiement réel.','Test boat request between boarding points. Manual quote and assignment; no marine navigation or payment.'):tr('سيحدد المدير السعر بعد دراسة الطلب.','Le gestionnaire établira le devis.','The manager will provide a quote.')),
 if(widget.code!='boat')OutlinedButton.icon(onPressed:locked?null:_pickLocations,icon:const Icon(Icons.map_outlined),label:Text(tr('استخدم GPS أو اختر من الخريطة','GPS ou choix sur la carte','Use GPS or choose on map'))),
 TextField(controller:pickup,enabled:!locked,maxLength:220,decoration:InputDecoration(labelText:widget.code=='boat'?tr('ميناء / نقطة الانطلاق','Port de départ','Departure port'):tr('مكان الانطلاق','Départ','Pickup'))),
 if(widget.code!='boat'&&addresses.isNotEmpty)PopupMenuButton<String>(enabled:!locked,onSelected:(v)=>setState(()=>pickup.text=v),itemBuilder:(_)=>[for(final a in addresses)PopupMenuItem(value:'${a['address']}',child:Text('${a['label']}'))],child:Text(tr('اختر عنوانًا محفوظًا','Adresse favorite','Saved address'))),
 TextField(controller:destination,enabled:!locked,maxLength:220,decoration:InputDecoration(labelText:widget.code=='boat'?tr('ميناء / نقطة الوصول','Port d’arrivée','Arrival port'):tr('الوجهة','Destination','Destination'))),
 TextField(controller:details,enabled:!locked,maxLength:500,maxLines:3,decoration:InputDecoration(labelText:tr('تفاصيل الطلب والاحتياجات','Détails et besoins','Details and requirements'))),
 TextField(controller:qty,enabled:!locked,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:widget.code=='boat'?tr('عدد الركاب','Nombre de passagers','Passengers'):widget.code=='hourly'?tr('عدد الساعات','Nombre d’heures','Hours'):tr('الكمية','Quantité','Quantity'))),
 OutlinedButton.icon(onPressed:locked?null:_date,icon:const Icon(Icons.calendar_today_outlined),label:Text(when?.toString().substring(0,16)??tr('موعد لاحق (اختياري)','Planifier (optionnel)','Schedule (optional)'))),
 if(when!=null)TextButton(onPressed:locked?null:()=>setState(()=>when=null),child:Text(tr('إزالة الموعد','Sans rendez-vous','Remove schedule'))),
 if(message.isNotEmpty)Text(message),
 ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:Text(tr('إغلاق','Fermer','Close'))),FilledButton(onPressed:busy?null:_submit,child:Text(busy?tr('انتظر…','Patientez…','Wait…'):tr('إرسال الطلب','Envoyer','Submit')))]);
}

/// Uses the same map, GPS validation and address search as normal bookings.
class _SpecialMapPicker extends StatefulWidget {
  const _SpecialMapPicker({required this.language});
  final int language;
  @override State<_SpecialMapPicker> createState()=>_SpecialMapPickerState();
}
class _SpecialMapPickerState extends State<_SpecialMapPicker> {
  LatLng? _pickup,_destination;
  String? _pickupLabel,_destinationLabel;
  String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  void _selected(RidePoint role,LatLng point){
    if(!point.latitude.isFinite||!point.longitude.isFinite||
        point.latitude<18||point.latitude>38||point.longitude< -9||point.longitude>13){
      releaseNotice(context,tr('اختر موقعًا داخل نطاق التجربة.','Choisissez un lieu dans la zone test.','Select a point within the test area.'));
      return;
    }
    setState((){
      if(role==RidePoint.pickup){_pickup=point;_pickupLabel=null;}
      else {_destination=point;_destinationLabel=null;}
    });
  }
  void _address(RidePoint role,LatLng point,String title){
    if(!mounted)return;
    final current=role==RidePoint.pickup?_pickup:_destination;
    if(current==null||current.latitude!=point.latitude||current.longitude!=point.longitude)return;
    setState((){
      if(role==RidePoint.pickup)_pickupLabel=title;
      else _destinationLabel=title;
    });
  }
  String _format(LatLng point,String? label)=>deligoServiceLocation(point.latitude,point.longitude,label);
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,
    child:Scaffold(appBar:AppBar(title:Text(tr('حدد مكان الخدمة','Choisir les lieux','Choose service locations'))),
      body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          RideMap(language:widget.language,autoLocate:true,canEdit:true,
            apiKey:const String.fromEnvironment('GEOAPIFY_API_KEY'),
            title:tr('مكان الانطلاق والوجهة','Départ et destination','Pickup and destination'),
            instructions:tr('استعمل موقعك أو اختر النقاط من الخريطة أو البحث.',
              'Utilisez votre position ou choisissez les lieux sur la carte ou via la recherche.',
              'Use your location or choose points on the map or search.'),
            missingKey:tr('مفتاح البحث غير متوفر. يمكنك كتابة العنوان في الطلب.',
              'Clé de recherche indisponible. Saisissez l’adresse dans la demande.',
              'Search key unavailable. Enter the address in the request.'),
            pickupLabel:tr('مكان الانطلاق','Départ','Pickup'),
            destinationLabel:tr('الوجهة','Destination','Destination'),
            clearLabel:tr('مسح النقاط','Effacer','Clear'),
            tileError:tr('تعذر تحميل الخريطة','Carte indisponible','Map unavailable'),
            pickup:_pickup,destination:_destination,routeSegments:const [],
            onPointSelected:_selected,onAddressResolved:_address,
            onClear:()=>setState((){_pickup=null;_destination=null;_pickupLabel=null;_destinationLabel=null;})),
          const SizedBox(height:12),
          Text(tr('ستُضاف النقاط التي تؤكدها إلى الطلب ويمكنك مراجعتها قبل الإرسال.',
            'Les points confirmés seront ajoutés à la demande, que vous pourrez vérifier.',
            'Confirmed points will be added to the request for review before submission.')),
          const SizedBox(height:8),
          FilledButton.icon(
            onPressed:_pickup==null&&_destination==null?null:()=>Navigator.pop(context,<String,String>{
              if(_pickup!=null)'pickup':_format(_pickup!,_pickupLabel),
              if(_destination!=null)'destination':_format(_destination!,_destinationLabel),
            }),
            icon:const Icon(Icons.check),label:Text(tr('تأكيد النقاط','Confirmer les points','Confirm points'))),
        ])))));
}
