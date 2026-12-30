import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'deligo_vehicles.dart';

const _green=Color(0xFF075F54);
const _red=Color(0xFF9C382C);
const _muted=Color(0xFF52645E);
const _bucket='deligo-driver-demo-docs';
const _slots=['license','vehicle','insurance'];

class DriverApplication {
  DriverApplication.fromJson(Object? value)
    : id=_required(value,'driver_id'),name=_required(value,'display_name'),
      status=_required(value,'status'),created=DateTime.parse(_required(value,'created_at')),
      slots=_parseSlots(value),vehicleCode=(value is Map) ? (value['vehicle_code'] as String?) : null {
    if(!['waiting','draft','submitted','approved','rejected'].contains(status))throw const FormatException('Invalid application status');
  }
  final String id,name,status;
  final String? vehicleCode;
  final DateTime created;
  final Set<String> slots;
  static String _required(Object? v,String key){
    if(v is! Map||v[key] is! String)throw const FormatException('Invalid application');
    return v[key] as String;
  }
  static Set<String> _parseSlots(Object? value){
    if(value is! Map||value['slots'] is! List)throw const FormatException('Invalid document slots');
    final slots=(value['slots'] as List).whereType<String>().toSet();
    if(!slots.every(_slots.contains))throw const FormatException('Invalid slot');
    return Set.unmodifiable(slots);
  }
}

/// Dedicated queue. No signed URLs, no real identity documents, no public file links.
class DriverApplicationsPanel extends StatefulWidget {
  const DriverApplicationsPanel({super.key,required this.language,required this.refreshVersion,required this.onChanged});
  final int language;
  final DateTime? refreshVersion;
  final Future<void> Function() onChanged;
  @override
  State<DriverApplicationsPanel> createState()=>_DriverApplicationsPanelState();
}

class _DriverApplicationsPanelState extends State<DriverApplicationsPanel> with WidgetsBindingObserver {
  final _client=Supabase.instance.client;
  List<DriverApplication>? _items;
  final Map<String,Set<String>> _viewed={};
  Uint8List? _preview;
  String? _previewId,_previewSlot,_message;
  bool _busy=false,_failed=false,_denied=false,_visible=true;
  int _generation=0;
  String t(String ar,String fr,String en)=>[ar,fr,en][widget.language];

  @override
  void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_load();}
  @override
  void didUpdateWidget(covariant DriverApplicationsPanel old){
    super.didUpdateWidget(old);
    if(widget.refreshVersion!=old.refreshVersion&&!_busy)_load();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    if(!mounted)return;
    if(!_visible){
      _generation++;
      setState((){_items=null;_preview=null;_viewed.clear();_busy=false;_message=null;});
    } else {_load();}
  }
  @override
  void dispose(){_generation++;WidgetsBinding.instance.removeObserver(this);super.dispose();}

  void _clearPreview(){_preview=null;_previewId=null;_previewSlot=null;}
  Future<void> _load() async {
    if(!mounted||!_visible||_busy)return;
    final generation=++_generation;
    setState((){_busy=true;_failed=false;_denied=false;});
    try{
      final data=await _client.rpc('deligo_admin_applications').timeout(const Duration(seconds:18));
      if(!mounted||generation!=_generation||!_visible)return;
      if(data is! Map||data['approved'] is! bool)throw const FormatException('Invalid response');
      if(data['approved']!=true){setState((){_denied=true;_items=null;_clearPreview();_viewed.clear();});return;}
      final raw=data['applications'];
      if(raw is! List||raw.length>50)throw const FormatException('Invalid page');
      final rows=raw.map(DriverApplication.fromJson).toList(growable:false);
      setState((){
        _items=rows;
        _viewed.removeWhere((id,_)=>!rows.any((a)=>a.id==id&&a.status=='submitted'));
        if(!rows.any((a)=>a.id==_previewId&&['submitted','approved','rejected'].contains(a.status)))_clearPreview();
      });
    }catch(_){
      if(mounted&&generation==_generation)setState((){_failed=true;_items=null;_clearPreview();_viewed.clear();});
    }finally{if(mounted&&generation==_generation)setState(()=>_busy=false);}
  }
  String _status(String status)=>switch(status){
    'waiting'=>t('في انتظار فتح الرفع','Attente du dépôt','Waiting for upload access'),
    'draft'=>t('الرفع متاح','Dépôt autorisé','Uploads enabled'),
    'submitted'=>t('قيد المراجعة','En examen','Under review'),
    'approved'=>t('معتمد','Approuvé','Approved'),
    _=>t('مرفوض','Refusé','Rejected'),
  };
  String _slot(String slot)=>switch(slot){
    'license'=>t('رخصة — نموذج','Permis — modèle','Licence sample'),
    'vehicle'=>t('مركبة — نموذج','Véhicule — modèle','Vehicle sample'),
    _=>t('تأمين — نموذج','Assurance — modèle','Insurance sample'),
  };
  String _result(String result)=>switch(result){
    'upload_allowed'=>t('تم فتح رفع النماذج.','Dépôt autorisé.','Demo uploads enabled.'),
    'approved'=>t('تم اعتماد السائق التجريبي.','Chauffeur test approuvé.','Test driver approved.'),
    'application_rejected'=>t('تم رفض الطلب.','Demande refusée.','Application rejected.'),
    'vehicle_required'=>t('يجب تحديد المركبة أولًا.','Véhicule requis.','Vehicle type required.'),
    'missing_documents'=>t('النماذج غير مكتملة.','Dossier incomplet.','Missing demo samples.'),
    'stage_changed'=>t('تغيرت حالة الطلب. حدّث الصفحة.','Statut modifié. Actualisez.','Application changed. Refresh.'),
    'role_conflict'=>t('الحساب مرتبط بدور آخر.','Compte lié à un autre rôle.','Account has another role.'),
    _=>t('العملية غير مؤكدة. تحقق من الحالة.','Opération non confirmée. Vérifiez le statut.','Operation unconfirmed. Check status.'),
  };
  Future<void> _openSample(DriverApplication app,String slot) async {
    if(_busy||!app.slots.contains(slot)||!['submitted','approved','rejected'].contains(app.status))return;
    final generation=++_generation;
    setState((){_busy=true;_message=null;_clearPreview();});
    try{
      final bytes=await _client.storage.from(_bucket).download('${app.id}/$slot.png').timeout(const Duration(seconds:20));
      if(bytes.isEmpty||bytes.length>262144)throw const FormatException('Unexpected file size');
      // Decode only expected PNG dimensions before marking the sample as viewed.
      if(bytes.length<24||bytes[0]!=137||bytes[1]!=80||bytes[2]!=78||bytes[3]!=71)throw const FormatException('Not PNG');
      final header=ByteData.sublistView(bytes);
      if(header.getUint32(16)!=640||header.getUint32(20)!=320)throw const FormatException('Unexpected demo dimensions');
      final codec=await ui.instantiateImageCodec(bytes,targetWidth:640);
      try{final frame=await codec.getNextFrame();frame.image.dispose();}finally{codec.dispose();}
      if(mounted&&generation==_generation&&_visible)setState((){
        _preview=bytes;_previewId=app.id;_previewSlot=slot;
        if(app.status=='submitted')_viewed.putIfAbsent(app.id,()=><String>{}).add(slot);
      });
    }catch(_){
      if(mounted&&generation==_generation)setState(()=>_message=t('تعذر فتح النموذج التجريبي أو لم يكن بالصورة المتوقعة.','Modèle indisponible ou format inattendu.','Demo sample unavailable or unexpected format.'));
    }finally{if(mounted&&generation==_generation)setState(()=>_busy=false);}
  }
  Future<void> _review(DriverApplication app,String action) async {
    if(_busy)return;
    final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(action=='approve'?t('اعتماد السائق التجريبي؟','Approuver le chauffeur test ?','Approve test driver?'):
        action=='allow_upload'?t('السماح برفع النماذج؟','Autoriser les modèles ?','Allow demo uploads?'):
        t('رفض طلب السائق؟','Refuser la demande ?','Reject application?')),
      content:Text(t('هذه عملية خاصة بالتطوير ولا تتحقق من الهوية أو الوثائق الحقيقية.','Opération de développement uniquement ; aucune vérification réelle.','Development only; no real identity or document verification.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(t('تراجع','Retour','Go back'))),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(t('تأكيد','Confirmer','Confirm')))],
    ));
    if(!mounted||accepted!=true||_busy||!_visible||_items==null)return;
    final generation=++_generation;
    setState((){_busy=true;_message=null;_clearPreview();});
    try{
      final result=await _client.rpc('deligo_admin_review_application',params:{'p_driver':app.id,'p_action':action}).timeout(const Duration(seconds:18));
      if(result is! String)throw const FormatException('Invalid review result');
      if(mounted&&generation==_generation)setState(()=>_message=_result(result));
    }catch(_){if(mounted&&generation==_generation)setState(()=>_message=_result('unknown'));}
    finally{if(mounted&&generation==_generation)setState(()=>_busy=false);}
    if(mounted){await _load();if(mounted)await widget.onChanged();}
  }
  Widget _card(DriverApplication app)=>Container(
    margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xFFDFE8E2))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(app.name,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800))),
        Text(_status(app.status),style:TextStyle(color:app.status=='rejected'?_red:_green,fontWeight:FontWeight.w700))]),
      const SizedBox(height:5),
      SelectableText(app.id,textDirection:TextDirection.ltr,style:const TextStyle(color:_muted,fontSize:12)),
      const SizedBox(height:10),
      Text(vehicleName(widget.language,app.vehicleCode),style:const TextStyle(fontWeight:FontWeight.w600)),
      const SizedBox(height:6),
      Text('${app.slots.length}/3 ${t('نماذج مرفوعة','modèles déposés','samples uploaded')}',style:const TextStyle(color:_muted)),
      if(['submitted','approved','rejected'].contains(app.status))...[
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          for(final slot in _slots)OutlinedButton.icon(
            onPressed:_busy||!app.slots.contains(slot)?null:()=>_openSample(app,slot),
            icon:Icon(_viewed[app.id]?.contains(slot)==true?Icons.check_circle_outline:Icons.image_outlined),
            label:Text(_slot(slot))),
        ]),
        if(_previewId==app.id&&_preview!=null)...[
          const SizedBox(height:10),
          Row(children:[Expanded(child:Text(_slot(_previewSlot!),style:const TextStyle(fontWeight:FontWeight.w700))),
            IconButton(onPressed:()=>setState(_clearPreview),icon:const Icon(Icons.close))]),
          Image.memory(_preview!,height:260,fit:BoxFit.contain,cacheWidth:640,errorBuilder:(_,__,___)=>Text(t('تعذر عرض النموذج','Modèle illisible','Cannot display sample'))),
        ],
      ],
      if(['waiting','draft','submitted'].contains(app.status))...[
        const SizedBox(height:12),
        Wrap(spacing:10,runSpacing:8,children:[
          if(app.status=='waiting')FilledButton.icon(onPressed:_busy?null:()=>_review(app,'allow_upload'),
            icon:const Icon(Icons.cloud_upload_outlined),label:Text(t('السماح برفع النماذج','Autoriser le dépôt','Allow uploads'))),
          if(app.status=='submitted')FilledButton.icon(
            onPressed:_busy||app.vehicleCode==null||(_viewed[app.id]?.length??0)!=3?null:()=>_review(app,'approve'),
            icon:const Icon(Icons.verified_user_outlined),label:Text(t('اعتماد السائق','Approuver','Approve driver'))),
          OutlinedButton(style:OutlinedButton.styleFrom(foregroundColor:_red),onPressed:_busy?null:()=>_review(app,'reject'),
            child:Text(t('رفض الطلب','Refuser','Reject'))),
        ]),
        if(app.status=='submitted')Padding(padding:const EdgeInsets.only(top:8),child:Text(t('افتح النماذج الثلاثة قبل الاعتماد.','Ouvrez les trois modèles avant approbation.','Open all three samples before approval.'),style:const TextStyle(fontSize:12,color:_muted))),
      ],
    ]),
  );
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(children:[Expanded(child:Text(t('طلبات اعتماد السائقين','Demandes chauffeurs','Driver applications'),style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800))),
      IconButton(tooltip:t('تحديث الطلبات','Actualiser demandes','Refresh applications'),onPressed:_busy?null:_load,icon:const Icon(Icons.refresh,color:_green))]),
    Text(t('ملفات اصطناعية للتجربة فقط — لا وثائق شخصية.','Modèles fictifs uniquement — aucun document personnel.','Fictional samples only — no personal documents.'),style:const TextStyle(color:_muted)),
    const SizedBox(height:12),
    if(_busy)const LinearProgressIndicator(),
    if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(_message!)),
    if(_denied||_failed)Text(t('تعذر التحقق من الصلاحية أو الطلبات. تحقق من SQL 0011.','Accès ou demandes indisponibles. Vérifiez SQL 0011.','Cannot verify access or applications. Check SQL 0011.'),style:const TextStyle(color:_red))
    else if(_items!=null&&_items!.isEmpty)Text(t('لا توجد طلبات اعتماد بعد.','Aucune demande.','No applications yet.'))
    else if(_items!=null)for(final app in _items!)_card(app),
  ]);
}
