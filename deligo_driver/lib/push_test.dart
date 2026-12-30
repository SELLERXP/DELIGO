import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Android-only opt-in. Supabase remains the account and notification authority.
/// A local preference contains owner/role/FID (not a Firebase private key).
/// No location, order details, or auth token is sent to Firebase.
class DeligoPush extends ValueNotifier<String> {
  DeligoPush._():super('off');
  static final instance=DeligoPush._();
  static const _ownerKey='deligo_push_owner_v1';
  static const _roleKey='deligo_push_role_v1';
  static const _fidKey='deligo_push_fid_v1';
  String? _owner,_role;
  int _language=0,_generation=0;
  Future<void>? _task;
  DateTime? _lastSync;
  bool _signingOut=false;
  static bool get supported=>!kIsWeb&&defaultTargetPlatform==TargetPlatform.android;
  SupabaseClient get _client=>Supabase.instance.client;
  bool get busy=>value=='busy';
  bool _current(int g,String owner)=>g==_generation&&!_signingOut&&_owner==owner&&_client.auth.currentUser?.id==owner;

  void attach(String role,int language) {
    if(!supported)return;
    final owner=_client.auth.currentUser?.id;
    if(owner==null)return;
    _language=language;
    if(_owner==owner&&_role==role)return;
    _generation++;_owner=owner;_role=role;_signingOut=false;_lastSync=null;
    value='off';
    unawaited(restore());
  }
  void language(int language)=>_language=language;
  Future<FirebaseMessaging> _messaging() async {
    if(Firebase.apps.isEmpty) await Firebase.initializeApp().timeout(const Duration(seconds:15));
    return FirebaseMessaging.instance;
  }
  Future<void> _run(Future<void> Function() action) async {
    if(_task!=null)return;
    final task=action();
    _task=task;
    try{await task;}finally{if(identical(_task,task))_task=null;}
  }
  Future<void> restore({bool onResume=false}) async {
    if(!supported||_owner==null||_role==null||_signingOut||_task!=null)return;
    if(onResume&&_lastSync!=null&&DateTime.now().difference(_lastSync!)<const Duration(minutes:15))return;
    final owner=_owner!,role=_role!,g=_generation;
    await _run(()async{
      try{
        final prefs=await SharedPreferences.getInstance();
        if(!_current(g,owner))return;
        final savedOwner=prefs.getString(_ownerKey);
        if(savedOwner!=owner||prefs.getString(_roleKey)!=role) {
          // A different account must opt in again; prevent old account alerts.
          if(savedOwner!=null) {
            try {
              final m=await _messaging();
              await m.setAutoInitEnabled(false).timeout(const Duration(seconds:8));
              await m.unregister().timeout(const Duration(seconds:10));
            }catch(_){}
            await _clear(prefs);
          }
          if(_current(g,owner))value='off';
          return;
        }
        await _enroll(owner,role,g,prefs,false);
      }catch(_){if(_current(g,owner))value='failed';}
    });
  }
  Future<void> enable() async {
    if(!supported||_owner==null||_role==null||_signingOut||_task!=null)return;
    final owner=_owner!,role=_role!,g=_generation;
    await _run(()async{
      try{
        final prefs=await SharedPreferences.getInstance();
        if(!_current(g,owner))return;
        await _enroll(owner,role,g,prefs,true);
      }catch(_){if(_current(g,owner))value='failed';}
    });
  }

  Future<void> _enroll(String owner,String role,int g,SharedPreferences prefs,bool prompt) async {
    if(!_current(g,owner))return;
    value='busy';
    // Retry after failed registration on the next resume, rather than suppressing it for 15 minutes.
    _lastSync=null;
    StreamSubscription<String>? sub;
    try{
      final m=await _messaging();
      if(!_current(g,owner))return;
      final settings=prompt
        ? await m.requestPermission(alert:true,badge:true,sound:true).timeout(const Duration(seconds:90))
        : await m.getNotificationSettings().timeout(const Duration(seconds:10));
      if(!_current(g,owner))return;
      if(settings.authorizationStatus!=AuthorizationStatus.authorized&&settings.authorizationStatus!=AuthorizationStatus.provisional) {
        final old=prefs.getString(_fidKey);
        if(prefs.getString(_ownerKey)==owner&&old!=null) {
          try{await _unregisterServer(role,old);}catch(_){}
        }
        value='permission';return;
      }
      final registered=Completer<String?>();
      sub=m.onRegistered.listen((fid){
        if(!registered.isCompleted&&fid.trim().isNotEmpty)registered.complete(fid);
      },onError:(Object _){if(!registered.isCompleted)registered.complete(null);});
      await m.register().timeout(const Duration(seconds:40));
      final fid=await registered.future.timeout(const Duration(seconds:20));
      if(!_current(g,owner))return;
      if(fid==null||fid.isEmpty){value='failed';return;}
      final old=prefs.getString(_ownerKey)==owner&&prefs.getString(_roleKey)==role?prefs.getString(_fidKey):null;
      // Persist before server registration so logout/retry can revoke this FID
      // even if network response is lost. Owner is only a local consent marker.
      await prefs.setString(_ownerKey,owner);
      await prefs.setString(_roleKey,role);
      await prefs.setString(_fidKey,fid);
      if(!_current(g,owner))return;
      if(old!=null&&old!=fid){try{await _unregisterServer(role,old);}catch(_){}}
      if(!_current(g,owner))return;
      final result=await _client.rpc('deligo_register_test_push',params:{
        'p_role':role,'p_fid':fid,'p_language':_language,
      }).timeout(const Duration(seconds:15));
      if(_current(g,owner)){
        if(result=='registered')_lastSync=DateTime.now();
        value=result=='registered'?'enabled':result=='limit_reached'?'limit':'failed';
      }
      // If signout started while the RPC was in flight, revoke using the old
      // session if still available; otherwise native unregister + expiry apply.
      else if(_client.auth.currentUser?.id==owner){try{await _unregisterServer(role,fid);}catch(_){}}
    }on TimeoutException{if(_current(g,owner))value='timeout';}
      catch(_){if(_current(g,owner))value='failed';}
      finally{await sub?.cancel();}
  }
  Future<bool> _unregisterServer(String role,String fid)async{
    return await _client.rpc('deligo_unregister_test_push',params:{'p_role':role,'p_fid':fid})
      .timeout(const Duration(seconds:10))=='unregistered';
  }
  Future<void> _clear(SharedPreferences prefs)async{
    await prefs.remove(_ownerKey);await prefs.remove(_roleKey);await prefs.remove(_fidKey);
  }

  Future<void> disable()async{
    if(!supported||busy||_task!=null||_role==null||_owner==null)return;
    final role=_role!,owner=_owner!;
    _generation++;
    await _run(()async{
      value='busy';
      final ok=await _disableLocal(owner,role);
      value=ok?'off':'stop_unconfirmed';
    });
  }
  Future<bool> _disableLocal(String? owner,String role)async{
    bool server=true,native=true;
    try{
      final prefs=await SharedPreferences.getInstance();
      final fid=prefs.getString(_fidKey);
      if(owner!=null&&_client.auth.currentUser?.id==owner&&prefs.getString(_ownerKey)==owner
          &&prefs.getString(_roleKey)==role&&fid!=null){
        try{server=await _unregisterServer(role,fid);}catch(_){server=false;}
      }
      try{
        final m=await _messaging();
        await m.setAutoInitEnabled(false).timeout(const Duration(seconds:8));
        await m.unregister().timeout(const Duration(seconds:10));
      }catch(_){native=false;}
      await _clear(prefs);
    }catch(_){return false;}
    // Either a confirmed server revoke or native unregister blocks future sends.
    return server&&native;
  }
  /// Called before Supabase logout. Do not disable an unrelated role/account.
  static Future<void> beforeSignOut(String role)async{
    if(!supported)return;
    final p=instance, owner=p._client.auth.currentUser?.id;
    p._signingOut=true;p._generation++;
    try{
      final pending=p._task;
      if(pending!=null){try{await pending.timeout(const Duration(seconds:12));}catch(_){}}
      await p._disableLocal(owner,role);
    }catch(_){/* don't prevent logout; generic notices & expiring bindings */}
    finally{p._owner=null;p._role=null;p._lastSync=null;p.value='off';}
  }
}

/// Same app-bar entry as the previous test stage; no FIDs displayed.
class PushTestButton extends StatefulWidget{
  const PushTestButton({super.key,required this.language,required this.role,this.showControl=true});
  final bool showControl;
  final int language;
  final String role;
  @override State<PushTestButton> createState()=>_PushTestButtonState();
}
class _PushTestButtonState extends State<PushTestButton> with WidgetsBindingObserver{
  final p=DeligoPush.instance;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override void initState(){
    super.initState();
    if(DeligoPush.supported){WidgetsBinding.instance.addObserver(this);p.attach(widget.role,widget.language);}
  }
  @override void didUpdateWidget(covariant PushTestButton oldWidget){
    super.didUpdateWidget(oldWidget);
    if(DeligoPush.supported)p.language(widget.language);
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed)unawaited(p.restore(onResume:true));
  }
  @override void dispose(){
    if(DeligoPush.supported)WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override Widget build(BuildContext context){
    if(!DeligoPush.supported||!widget.showControl)return const SizedBox.shrink();
    return ValueListenableBuilder<String>(valueListenable:p,builder:(context,status,_){
      return IconButton(tooltip:tr('إشعارات الهاتف','Notifications du téléphone','Phone notifications'),
        icon:Icon(status=='enabled'?Icons.notifications_active_outlined:Icons.notifications_none_outlined),
        onPressed:()=>showDialog<void>(context:context,builder:(_)=>_PushSettings(language:widget.language)));
    });
  }
}
/// Menu control; push lifecycle remains mounted on the home screen.
class DeligoPhoneNotificationsTile extends StatelessWidget {
  const DeligoPhoneNotificationsTile({super.key,required this.language});
  final int language;
  @override Widget build(BuildContext context)=>ListTile(
    minTileHeight:52, leading:const Icon(Icons.tune_outlined),
    title:Text(['إعدادات إشعارات الهاتف','Réglages des notifications','Phone notification settings'][language]),
    enabled:DeligoPush.supported,
    onTap:DeligoPush.supported?()=>showDialog<void>(context:context,builder:(_)=>_PushSettings(language:language)):null,
  );
}
class _PushSettings extends StatelessWidget{
  const _PushSettings({required this.language});
  final int language;
  String tr(String ar,String fr,String en)=>[ar,fr,en][language];
  String _status(String s)=>switch(s){
    'enabled'=>tr('تم تسجيل هاتفك لإشعارات Deligo.','Téléphone inscrit.','Your phone is registered.'),
    'permission'=>tr('اسمح بالإشعارات في إعدادات Android.','Autorisez les notifications Android.','Allow Android notifications in settings.'),
    'timeout'=>tr('انتهت مهلة الاتصال. حاول مرة أخرى.','Délai dépassé. Réessayez.','Timed out. Retry.'),
    'limit'=>tr('تم بلوغ حد خمسة أجهزة مسجلة لهذا الحساب.','Limite de cinq appareils atteinte.','Five-device limit reached.'),
    'failed'=>tr('تعذر تأكيد التسجيل. تحقق من الاتصال.','Inscription non confirmée.','Registration unconfirmed. Check connectivity.'),
    'stop_unconfirmed'=>tr('لم يؤكد أحد الخادمين الإيقاف؛ امنع الإشعارات من إعدادات Android إذا لزم.',
      'Arrêt non confirmé. Désactivez les notifications Android si nécessaire.',
      'Stop unconfirmed. Block notifications in Android settings if needed.'),
    'busy'=>tr('جارٍ الاتصال…','Connexion…','Connecting…'),
    _=>tr('إشعارات الهاتف غير مفعلة.','Notifications non activées.','Phone notifications are off.'),
  };
  @override Widget build(BuildContext context){
    final p=DeligoPush.instance;
    return Directionality(textDirection:language==0?TextDirection.rtl:TextDirection.ltr,child:
      ValueListenableBuilder<String>(valueListenable:p,builder:(context,s,_)=>AlertDialog(
        title:Text(tr('إشعارات الهاتف','Notifications du téléphone','Phone notifications')),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tr('اختيارية. يتلقى هذا الجهاز تنبيهًا عامًا عند حدوث تحديث في حسابك. تظهر تفاصيل الطلبات داخل التطبيق فقط.',
            'Facultatif. Une alerte générique est envoyée pour les mises à jour de votre compte. Les détails restent dans l’application.',
            'Optional. This device receives a generic alert for account updates; details stay inside the app.')),
          const SizedBox(height:12),Text(_status(s),style:const TextStyle(fontWeight:FontWeight.w700)),
          if(s=='enabled')Padding(padding:const EdgeInsets.only(top:8),child:Text(tr('التسجيل لا يثبت وصول التنبيه. اختبر والهاتف في الخلفية وتأكد من إعدادات إشعارات التطبيق.','L’inscription ne confirme pas la réception. Testez en arrière-plan et vérifiez les réglages Android.','Registration does not confirm delivery. Test in the background and check Android notification settings.'))),
          if(s=='busy')const LinearProgressIndicator(),
        ])),actions:[
          TextButton(onPressed:()=>Navigator.pop(context),child:Text(tr('إغلاق','Fermer','Close'))),
          if(s!='off'&&s!='busy')OutlinedButton(onPressed:()=>p.disable(),child:Text(tr('إيقاف','Désactiver','Turn off'))),
          if(s!='enabled')FilledButton(onPressed:s=='busy'?null:()=>p.enable(),child:Text(tr('تفعيل الإشعارات','Activer','Enable'))),
        ],
      )));
  }
}
