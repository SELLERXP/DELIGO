import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'deligo_vehicles.dart';

const _green=Color(0xFF075F54);
const _red=Color(0xFF9C382C);
const _bucket='deligo-driver-demo-docs';
const _slots=['license','vehicle','insurance'];

/// Creates visibly fictional PNG samples; no user document, camera or file
/// selection in this development-only version.
Future<Uint8List> _makeDemo(String slot) async {
  final title=switch(slot){
    'license'=>'Driving licence sample',
    'vehicle'=>'Vehicle document sample',
    'insurance'=>'Insurance sample',
    _=>throw const FormatException('Unknown slot'),
  };
  final recorder=ui.PictureRecorder();
  final canvas=ui.Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0,0,640,320),Paint()..color=const Color(0xFFF2F6F3));
  canvas.drawRect(const Rect.fromLTWH(0,0,640,74),Paint()..color=_green);
  void text(String value,double y,double size,Color color,{FontWeight weight=FontWeight.w500}) {
    final painter=TextPainter(text:TextSpan(text:value,style:TextStyle(color:color,fontSize:size,fontWeight:weight)),
      textDirection:TextDirection.ltr)..layout(maxWidth:594);
    painter.paint(canvas,Offset(24,y));
    painter.dispose();
  }
  text('DELIGO TEST DOCUMENT',20,26,Colors.white,weight:FontWeight.w800);
  text(title,99,26,_green,weight:FontWeight.w800);
  text('SAMPLE ONLY - NOT A VALID DOCUMENT',160,20,_red,weight:FontWeight.w800);
  text('No personal details. Development upload test.',211,20,const Color(0xFF52645E));
  text('DO NOT USE FOR IDENTITY VERIFICATION',262,18,_red);
  final picture=recorder.endRecording();
  try {
    final image=await picture.toImage(640,320);
    try {
      final data=await image.toByteData(format:ui.ImageByteFormat.png);
      if(data==null)throw const FormatException('PNG failed');
      return data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes);
    } finally {image.dispose();}
  } finally {picture.dispose();}
}

class DriverApplicationPanel extends StatefulWidget {
  const DriverApplicationPanel({super.key,required this.language,required this.onCheckDriver});
  final int language;
  final Future<void> Function() onCheckDriver;
  @override
  State<DriverApplicationPanel> createState()=>_DriverApplicationPanelState();
}
class _DriverApplicationPanelState extends State<DriverApplicationPanel> with WidgetsBindingObserver {
  final _name=TextEditingController();
  final _client=Supabase.instance.client;
  String? _status,_vehicle,_savedVehicle;
  Set<String> _uploaded={};
  bool _busy=false;
  bool _failed=false;
  bool _visible=true;
  Timer? _timer;
  String? _notice;
  String t(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer=Timer.periodic(const Duration(seconds:15),(_){
      if(mounted&&_visible&&!_busy&&_status!=null&&_status!='none'&&_status!='existing_driver'&&_status!='unavailable')_load();
    });
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    if(_visible&&!_busy&&mounted)_load();
  }
  @override
  void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);_name.dispose();super.dispose();}
  Future<void> _load() async {
    if(_busy||!mounted)return;
    setState((){_busy=true;_failed=false;});
    try {
      final data=await _client.rpc('deligo_driver_application_status').timeout(const Duration(seconds:15));
      if(data is! Map||data['status'] is! String)throw const FormatException('Invalid application');
      final status=data['status'] as String;
      if(!['none','waiting','draft','submitted','approved','rejected','unavailable','existing_driver'].contains(status))throw const FormatException('Invalid status');
      final raw=data['slots'];
      final slots=raw is List?raw.whereType<String>().where(_slots.contains).toSet():<String>{};
      if(mounted)setState((){_status=status;_uploaded=slots;_savedVehicle=data['vehicle_code'] as String?;});
    }catch(_){if(mounted)setState((){_status=null;_uploaded={};_failed=true;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  String _result(String code)=>switch(code){
    'requested'||'already_requested'=>t('تم حفظ طلب الاعتماد.','Demande enregistrée.','Application saved.'),
    'submitted'=>t('تم إرسال الطلب للمراجعة.','Demande envoyée pour examen.','Submitted for review.'),
    'missing_documents'=>t('يجب رفع النماذج الثلاثة أولًا.','Téléversez les trois modèles.','Upload all three samples first.'),
    'not_confirmed'=>t('أكد بريدك الإلكتروني أولًا.','Confirmez votre e-mail.','Confirm your email first.'),
    'invalid_values'=>t('نوع المركبة أو الاسم غير مقبول. اختر نوعًا صحيحًا.','Véhicule ou nom invalide.','Invalid vehicle type or name.'),
    'stage_changed'=>t('تغيرت مرحلة الطلب أو سبق حفظ المركبة. حدّث الحالة.','Étape modifiée ou véhicule déjà enregistré. Actualisez.','Application changed or vehicle already saved. Refresh.'),
    'role_conflict'=>t('استخدم حساب سائق مستقلًا.','Utilisez un compte distinct.','Use a separate driver account.'),
    _=>t('لم يؤكد الخادم العملية. تحقق من الحالة.','Opération non confirmée. Vérifiez le statut.','Not confirmed. Check status.'),
  };
  Future<void> _action(bool submit) async {
    if(_busy)return;
    final name=_name.text.trim();
    if(!submit&&_status=='none'&&(name.length<2||name.length>60)) {
      setState(()=>_notice=t('أدخل اسمًا تجريبيًا من حرفين إلى 60 حرفًا.','Saisissez un nom test de 2 à 60 caractères.','Enter a test name of 2–60 characters.'));return;
    }
    if((!submit&&_vehicle==null)||(submit&&_savedVehicle==null)){
      setState(()=>_notice=t('اختر نوع المركبة أولًا.','Choisissez le véhicule.','Choose a vehicle first.'));return;
    }
    setState((){_busy=true;_notice=null;});
    try{
      final data=submit?await _client.rpc('deligo_driver_submit_application').timeout(const Duration(seconds:15)):
        await _client.rpc('deligo_driver_request_application_vehicle',params:{'p_name':name,'p_vehicle':_vehicle}).timeout(const Duration(seconds:15));
      if(data is! String)throw const FormatException('Invalid response');
      if(mounted)setState(()=>_notice=_result(data));
     }on PostgrestException catch(error){
      if(mounted)setState(()=>_notice=vehicleBackendMessage(widget.language,error.code));
    }catch(_){if(mounted)setState(()=>_notice=_result('unknown'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _upload(String slot) async {
    if(_busy||_status!='draft'||_uploaded.contains(slot))return;
    final user=_client.auth.currentUser;
    if(user==null)return;
    setState((){_busy=true;_notice=null;});
    try{
      final bytes=await _makeDemo(slot);
      if(bytes.isEmpty||bytes.length>262144)throw const FormatException('Invalid sample size');
      await _client.storage.from(_bucket).uploadBinary('${user.id}/$slot.png',bytes,
        fileOptions:const FileOptions(upsert:false,contentType:'image/png',cacheControl:'0')).timeout(const Duration(seconds:25));
      if(mounted)setState(()=>_notice=t('تم رفع النموذج التجريبي.','Modèle test téléversé.','Demo sample uploaded.'));
    }catch(_){if(mounted)setState(()=>_notice=t('تعذر تأكيد الرفع. تحقق من الحالة والاتصال.','Téléversement non confirmé. Vérifiez le statut et la connexion.','Upload unconfirmed. Check status and connection.'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  String _label(String slot)=>switch(slot){
    'license'=>t('رخصة القيادة — نموذج','Permis — modèle','Licence sample'),
    'vehicle'=>t('وثيقة المركبة — نموذج','Véhicule — modèle','Vehicle sample'),
    _=>t('التأمين — نموذج','Assurance — modèle','Insurance sample'),
  };
  String _title()=>switch(_status){
    'none'=>t('طلب اعتماد سائق','Demande chauffeur','Driver application'),
    'waiting'=>t('في انتظار فتح الرفع','En attente d’autorisation de dépôt','Waiting for upload permission'),
    'draft'=>t('ارفع النماذج التجريبية','Téléversez les modèles test','Upload demo samples'),
    'submitted'=>t('الطلب قيد المراجعة','Demande en cours d’examen','Under review'),
    'approved'||'existing_driver'=>t('تحقق من اعتماد الحساب','Vérifiez votre autorisation','Check account approval'),
    'rejected'=>t('تم رفض الطلب التجريبي','Demande test refusée','Test application rejected'),
    'unavailable'=>t('يلزم حساب مستقل ومؤكد','Compte distinct et confirmé requis','Separate confirmed account required'),
    _=>t('التحقق من الطلب…','Vérification…','Checking application…'),
  };
  @override
  Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18),border:Border.all(color:const Color(0xFFE0E8E3))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(_title(),style:const TextStyle(color:_green,fontWeight:FontWeight.w800,fontSize:21)),
      const SizedBox(height:8),
      if(_busy)const LinearProgressIndicator(),
      if(_failed)Text(t('تعذر التحقق من الطلب. تحقق من SQL 0011 والاتصال.','Vérifiez SQL 0011 et la connexion.','Check SQL 0011 and connection.'),style:const TextStyle(color:_red)),
      if(_notice!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(_notice!)),
      if(_status=='none')...[
        Text(t('أرسل طلبًا تجريبيًا باسم غير حقيقي. لا تتطلب هذه المرحلة وثائق شخصية.','Soumettez une demande avec un nom de test. Aucun document personnel.','Submit with a test alias. No personal documents.')),
        const SizedBox(height:10),
        TextField(controller:_name,enabled:!_busy,maxLength:60,decoration:InputDecoration(labelText:t('اسم تجريبي','Nom de test','Test name'))),
        DeligoVehiclePicker(language:widget.language,value:_vehicle,onChanged:_busy?null:(v)=>setState(()=>_vehicle=v)),
        const SizedBox(height:8),
        FilledButton(onPressed:_busy||_vehicle==null?null:()=>_action(false),child:Text(t('إرسال طلب اعتماد','Envoyer la demande','Request approval'))),
      ],
      if(_savedVehicle!=null)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.directions_car_outlined),title:Text(vehicleName(widget.language,_savedVehicle))),
      if(_savedVehicle==null&&['waiting','draft','submitted'].contains(_status))...[
        DeligoVehiclePicker(language:widget.language,value:_vehicle,onChanged:_busy?null:(v)=>setState(()=>_vehicle=v)),
        FilledButton(onPressed:_busy||_vehicle==null?null:()=>_action(false),child:Text(t('حفظ وسيلة النقل','Enregistrer le véhicule','Save vehicle type'))),
      ],
      if(_status=='waiting')Text(t('افتح طلبك في لوحة المدير واختر السماح برفع النماذج.','L’administration doit autoriser le dépôt.','An admin must allow demo uploads.')),
      if(_status=='draft')...[
        Text(t('الأزرار ترفع صورًا اصطناعية مكتوبًا عليها TEST. لا تختار ملفاتك الشخصية.','Les boutons envoient uniquement des images TEST fictives.','Buttons upload fictional TEST images only.')),
        const SizedBox(height:12),
        for(final slot in _slots)Padding(padding:const EdgeInsets.only(bottom:9),child:OutlinedButton.icon(
          onPressed:_busy||_uploaded.contains(slot)?null:()=>_upload(slot),
          icon:Icon(_uploaded.contains(slot)?Icons.check_circle_outline:Icons.cloud_upload_outlined),
          label:Text(_uploaded.contains(slot)?'${_label(slot)} ✓':_label(slot)))),
        FilledButton(onPressed:_busy||_uploaded.length!=3||_savedVehicle==null?null:()=>_action(true),child:Text(t('إرسال للمراجعة','Soumettre pour examen','Submit for review'))),
      ],
      if(_status=='submitted')Text(t('المدير يراجع النماذج، ثم يعتمد حساب الاختبار أو يرفضه.','L’admin examine les modèles avant sa décision.','The admin reviews samples before deciding.')),
      if(_status=='rejected')Text(t('الطلب مغلق في هذه النسخة. تواصل مع مدير الاختبار.','Demande clôturée dans cette version. Contactez l’admin.','Application closed in this version. Contact your test admin.')),
      if(_status=='existing_driver'||_status=='approved')Text(t('إذا تم اعتمادك أو إعادة تفعيلك، حدّث صلاحيات السائق.','Si vous avez été approuvé ou réactivé, actualisez vos droits.','If approved or re-enabled, refresh driver access.')),
      const SizedBox(height:10),
      OutlinedButton.icon(onPressed:_busy?null:()async{await _load();if(mounted)await widget.onCheckDriver();},
        icon:const Icon(Icons.refresh),label:Text(t('تحديث الطلب والصلاحية','Actualiser demande et accès','Refresh application and access'))),
    ]),
  );
}
