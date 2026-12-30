import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Test-only settings. No raw driver locations are returned to the admin UI.
class DispatchSettings extends StatefulWidget {
  const DispatchSettings({super.key,required this.language});
  final int language;
  @override
  State<DispatchSettings> createState()=>_DispatchSettingsState();
}
class _DispatchSettingsState extends State<DispatchSettings> {
  final _client=Supabase.instance.client;
  bool _loading=true,_saving=false,_enabled=false,_approved=false;
  int _initial=3,_max=12,_seconds=30,_fresh=0;
  String? _revision,_message,_safeCode;
  bool? _serverEnabled;
  String _safeErrorCode(PostgrestException e) {
    final code=e.code??'';
    return RegExp(r'^[A-Z0-9]{5,10}$').hasMatch(code) ? code : 'RPC';
  }
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override
  void initState(){super.initState();_load();}
  Future<bool> _load() async {
    if(!mounted)return false;
    setState((){_loading=true;_message=null;_safeCode=null;});
    try{
      final raw=await _client.rpc('deligo_admin_dispatch_settings').timeout(const Duration(seconds:15));
      if(!mounted)return false;
      if(raw is! Map || raw['approved']!=true){setState((){_approved=false;_serverEnabled=null;_message='not_approved';});return false;}
      final revision=raw['revision'];
      final initial=raw['initial_km'],max=raw['max_km'],seconds=raw['expand_seconds'],fresh=raw['fresh_drivers'];
      if(revision is! String || initial is! int || max is! int || seconds is! int || fresh is! int || raw['enabled'] is! bool
        || initial<1||initial>10||max<initial||max>30||seconds<15||seconds>120) {
        throw const FormatException('Invalid settings');
      }
      setState((){_approved=true;_revision=revision;_enabled=raw['enabled'] as bool;
        _serverEnabled=_enabled;_initial=initial;_max=max;_seconds=seconds;_fresh=fresh;});
      return true;
    }on PostgrestException catch(e){
      if(mounted)setState((){_approved=false;_serverEnabled=null;_message='unavailable';_safeCode=_safeErrorCode(e);});
      return false;
    }catch(_){
      if(mounted)setState((){_approved=false;_serverEnabled=null;_message='unavailable';});
      return false;
    }
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _save() async {
    if(_saving||_loading||!_approved||_revision==null)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr('حفظ إعدادات البحث؟','Enregistrer les réglages ?','Save search settings?')),
      content:Text(_enabled?tr('سيتطلب استقبال الطلبات التجريبية موقعًا حديثًا من السائقين. تأكد من تحديث تطبيق السائق أولًا.',
        'Une position récente sera requise. Mettez à jour l’application chauffeur avant activation.',
        'A recent driver position will be required. Update the driver app before enabling.')
        :tr('سيعود عرض الطلبات التجريبية إلى الوضع السابق، وتُحذف مواقع البحث المحفوظة.',
          'Retour au mode précédent et suppression des positions de recherche.',
          'Return to legacy offers and delete stored matching positions.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Annuler','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('حفظ','Enregistrer','Save')))],
    ));
    if(!mounted||ok!=true)return;
    final desiredEnabled=_enabled,desiredInitial=_initial,desiredMax=_max,desiredSeconds=_seconds;
    final revision=_revision;
    setState((){_saving=true;_message=null;_safeCode=null;});
    String msg;
    String? code;
    try{
      final result=await _client.rpc('deligo_admin_set_dispatch',params:{
        'p_revision':revision,'p_enabled':desiredEnabled,'p_initial':desiredInitial,
        'p_max':desiredMax,'p_expand':desiredSeconds,
      }).timeout(const Duration(seconds:20));
      msg=switch(result){
        'updated'=>'unconfirmed',
        'version_changed'=>'conflict',
        'busy_retry'=>'busy_retry',
        'not_approved'=>'not_approved',
        'invalid_values'=>'invalid_values',
        _=>'unconfirmed',
      };
    }on TimeoutException{
      msg='unconfirmed';code='TIMEOUT';
    }on PostgrestException catch(e){
      code=_safeErrorCode(e);
      msg=['40P01','40001','55P03','57014'].contains(code)?'busy_retry':'unconfirmed';
    }catch(_){msg='unconfirmed';}
    if(!mounted)return;
    final loaded=await _load();
    if(!mounted)return;
    // Read back authoritative settings. Never claim a save based on a timeout
    // alone; don't silently overwrite newer edits. If current values already
    // match the request, the required state is verified, regardless of retry.
    final verified=loaded&&_approved&&_enabled==desiredEnabled&&_initial==desiredInitial
      &&_max==desiredMax&&_seconds==desiredSeconds;
    setState((){_saving=false;_message=verified?'saved':msg;_safeCode=verified?null:code??_safeCode;});
  }
  String _describe(String code)=>switch(code){
    'saved'=>tr('تم التحقق من الإعدادات المحفوظة على الخادم.','Réglages vérifiés sur le serveur.','Server settings verified.'),
    'busy_retry'=>tr('الخادم مشغول بتحديث المواقع. أوقف بحث السائق مؤقتًا ثم حدّث الصفحة وأعد الحفظ.',
      'Le serveur traite des positions. Arrêtez la recherche chauffeur, actualisez et réessayez.',
      'Server busy updating positions. Stop driver search, refresh and retry.'),
    'not_approved'=>tr('هذا الحساب غير معتمد كمدير.','Ce compte n’est pas administrateur.','This account is not an approved admin.'),
    'invalid_values'=>tr('تحقق من نطاق البحث والمدة.','Vérifiez le rayon et la durée.','Check radius and interval.'),
    'conflict'=>tr('تغيرت الإعدادات من جلسة أخرى. راجع القيم الجديدة.','Réglages modifiés ailleurs. Vérifiez.','Settings changed elsewhere. Review new values.'),
    'unconfirmed'=>tr('تعذر تأكيد الحفظ. تحقق من الإعدادات الفعلية.','Enregistrement non confirmé. Vérifiez.','Save unconfirmed. Verify current settings.'),
    _=>tr('تعذر تحميل الإعدادات أو لا تملك الصلاحية.','Réglages indisponibles ou non autorisés.','Settings unavailable or not authorized.'),
  };
  Widget _number(String label,int value,int min,int max,ValueChanged<int> onChanged){
    final options=List.generate(max-min+1,(i)=>min+i);
    return Row(children:[Expanded(child:Text(label)),
      DropdownButton<int>(value:value,items:[for(final n in options) DropdownMenuItem(value:n,child:Text('$n'))],
        onChanged:_saving?null:(n){if(n!=null)onChanged(n);})]);
  }
  @override
  Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(22),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18),
      border:Border.all(color:const Color(0xFFDFE8E2))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(tr('توزيع الطلبات حسب الموقع','Répartition par proximité','Nearby dispatch'),
        style:const TextStyle(fontWeight:FontWeight.w900,fontSize:23))),
        IconButton(onPressed:_loading||_saving?null:()=>_load(),icon:const Icon(Icons.refresh),
          tooltip:tr('تحديث','Actualiser','Refresh'))]),
      if(_loading) const LinearProgressIndicator(),
      if(_message!=null) Padding(padding:const EdgeInsets.symmetric(vertical:10),
        child:Text(_describe(_message!)+(_safeCode==null?'':' [$_safeCode]'),style:TextStyle(color:_message=='saved'?const Color(0xFF075F54):const Color(0xFF9B382C)))),
      if(!_loading&&!_approved) Text(tr('تحقق من صلاحية المدير وتنفيذ SQL 0015.','Vérifiez les droits et la migration 0015.','Check admin access and migration 0015.')),
      if(_approved) ...[
        if(_serverEnabled!=null) Text(
          _serverEnabled! ? tr('حالة الخادم: البحث القريب مفعّل','Serveur : proximité active','Server: nearby search on')
            : tr('حالة الخادم: البحث القريب متوقف (تجريبي)','Serveur : proximité inactive (test)','Server: nearby search off (test)'),
          style:const TextStyle(fontWeight:FontWeight.w700),
        ),
        SwitchListTile(contentPadding:EdgeInsets.zero,value:_enabled,
          onChanged:_saving||_loading?null:(v)=>setState(()=>_enabled=v),
          title:Text(tr('تفعيل البحث القريب','Activer la proximité','Enable nearby search')),
          subtitle:Text(tr('تجريبي فقط • لا نقل أو دفع حقيقي','Test uniquement','Test only'))),
        const Divider(),
        Text(tr('السائقون ذوو موقع حديث','Chauffeurs avec position récente','Drivers with recent location')),
        Text('$_fresh',style:const TextStyle(fontSize:30,fontWeight:FontWeight.w900,color:Color(0xFF075F54))),
        const SizedBox(height:14),
        _number(tr('نطاق البداية (كم)','Rayon initial (km)','Initial radius (km)'),_initial,1,10,(v)=>setState((){_initial=v;if(_max<v)_max=v;})),
        _number(tr('الحد الأقصى (كم)','Rayon maximum (km)','Maximum radius (km)'),_max,_initial,30,(v)=>setState(()=>_max=v)),
        _number(tr('مدة كل توسّع (ثانية)','Délai d’extension (s)','Expansion interval (s)'),_seconds,15,120,(v)=>setState(()=>_seconds=v)),
        const Divider(),
        Text(tr('الآن: $_initial كم، بعد $_seconds ثانية: ${(_initial*2<_max)?_initial*2:_max} كم، بعد ${_seconds*2} ثانية: $_max كم.',
          'Initial: $_initial km, après $_seconds s: ${(_initial*2<_max)?_initial*2:_max} km, après ${_seconds*2} s: $_max km.',
          'Initial: $_initial km, after $_seconds s: ${(_initial*2<_max)?_initial*2:_max} km, after ${_seconds*2} s: $_max km.'),
          style:const TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:10),
        Text(tr('بحث جوي تقريبي، مع توسع عند عدم قبول الطلب؛ يُعاد التحقق عند القبول. لا تعرض هذه الصفحة إحداثيات السائقين.',
          'Distance à vol d’oiseau, extension si non acceptée. Vérification à l’acceptation. Aucune coordonnée affichée.',
          'Approximate straight-line search expands while unaccepted; rechecked at acceptance. No driver coordinates displayed.')),
        const SizedBox(height:18),
        FilledButton(onPressed:_saving||_loading?null:()=>_save(),child:Text(tr('حفظ الإعدادات','Enregistrer','Save settings'))),
      ],
    ]),
  );
}
