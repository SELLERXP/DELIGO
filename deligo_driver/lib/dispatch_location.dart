import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'map_appearance.dart';
import 'deligo_gps.dart';

/// Own device map + opt-in foreground matching. Exact GPS stays on the device
/// until a separate trip-sharing action; matching only sends rounded fixes.
class DispatchLocation extends StatefulWidget {
  const DispatchLocation({super.key, required this.owner, required this.language,
    required this.initialKm, required this.maxKm, required this.expandSeconds,
    required this.locationReady, required this.canMatch, required this.nearbyEnabled,
    required this.onChanged,this.immersive=false,this.afterMap});
  final String owner;
  final int language, initialKm, maxKm, expandSeconds;
  final bool locationReady, canMatch, nearbyEnabled;
  final VoidCallback onChanged;
  final bool immersive;
  final Widget? afterMap;
  @override State<DispatchLocation> createState()=>_DispatchLocationState();
}

class _DispatchFailure implements Exception {
  const _DispatchFailure(this.code);
  final String code;
}

class _DispatchLocationState extends State<DispatchLocation> with WidgetsBindingObserver {
  final _client=Supabase.instance.client;
  final _map=MapController();
  static const _overview=LatLng(28.5,2.6);
  static const _green=Color(0xFF075F54);  static const _apiKey=String.fromEnvironment('GEOAPIFY_API_KEY');
  bool _mapTileError=false;
  int _mapTileRevision = 0;
  bool _mapBright = true;
  String? _mapDiagnostic;
  void _reportDeligoTileDiagnostic(String code) {
    final revision = _mapTileRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _mapTileRevision && _mapDiagnostic != code) {
        setState(() => _mapDiagnostic = code);
      }
    });
  }
  void _onMapTileError(){
    if(_mapTileError||!mounted)return;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!_mapTileError)setState(()=>_mapTileError=true);
    });
  }
  Position? _fix;
  Position? _nearFix;
  int? _lastGpsAccuracy;
  Timer? _timer;
  String? _token,_issue;
  DateTime? _publishedAt;
  int _generation=0;
  bool _foreground=false,_busy=false,_mapReady=false,_centered=false;
  bool _prefsReady=false,_optedIn=false,_savingConsent=false,_dialog=false;
  bool _permissionAttempted=false;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  String get _prefKey=>'deligo_nearby_auto_v1_${widget.owner}';
  bool get _sameOwner=>_client.auth.currentUser?.id==widget.owner;
  bool get _share=>widget.canMatch&&_optedIn&&_prefsReady&&_sameOwner;
  bool _live(int g)=>mounted&&_sameOwner&&_foreground&&g==_generation;
  bool _visible(AppLifecycleState? state)=>state==null||state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
  Position? get _visibleFix {
    final exact = _fix, preview = _nearFix;
    final now = DateTime.now();
    if (exact != null && deligoPositionIssue(exact, now: now, maxAccuracy: deligoDispatchAccuracy) == null) return exact;
    if (preview != null && deligoCanPreview(preview, now)) return preview;
    return null;
  }
  LatLng? get _point {
    final p = _visibleFix;
    return p == null ? null : LatLng(p.latitude, p.longitude);
  }
  bool get _validPublication=>_token!=null&&_publishedAt!=null&&
      DateTime.now().difference(_publishedAt!)<const Duration(seconds:60);

  @override void initState(){
    super.initState();
    _foreground=_visible(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restore());
    _timer=Timer.periodic(const Duration(seconds:20),(_)=>unawaited(_tick(prompt:!kIsWeb&&!_permissionAttempted)));
    WidgetsBinding.instance.addPostFrameCallback((_)=>_tick(prompt:!kIsWeb));
  }
  Future<void> _restore()async{
    try{
      final prefs=await SharedPreferences.getInstance();
      if(!mounted||!_sameOwner)return;
      setState((){_prefsReady=true;_optedIn=prefs.getBool(_prefKey)??false;});
      if(_optedIn&&_permissionAttempted)unawaited(_tick());
    }catch(_){
      if(mounted)setState((){_prefsReady=true;_optedIn=false;_issue='preferences';});
    }
  }
  Future<bool> _revoke(String token)async{
    if(!_sameOwner)return false;
    try{return await _client.rpc('deligo_driver_dispatch_stop',params:{'p_token':token})
        .timeout(const Duration(seconds:10))=='stopped';}catch(_){return false;}
  }
  // Invalidate before awaiting: a late old publication is revoked by _tick.
  void _stopPublication(){
    _generation++;
    final old=_token;_token=null;_publishedAt=null;
    if(old!=null)unawaited(_revoke(old).then((ok){
      if(!ok&&mounted&&_foreground&&_token==null){
        setState(()=>_issue='stop_unconfirmed');
      }
    }));
  }
  @override void didUpdateWidget(covariant DispatchLocation old){
    super.didUpdateWidget(old);
    if(old.canMatch!=widget.canMatch){
      if(!widget.canMatch)_stopPublication();
      else WidgetsBinding.instance.addPostFrameCallback((_)=>_tick());
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    final visible=_visible(state);
    if(visible==_foreground)return;
    _foreground=visible;
    if(!visible){
      _stopPublication();
      if(mounted)setState((){_fix=null;_nearFix=null;_lastGpsAccuracy=null;_centered=false;});
    }else{
      if(mounted)setState((){});
      unawaited(_tick(prompt:!kIsWeb&&!_permissionAttempted));
    }
  }
  Future<Position> _read(bool prompt,int generation)async{
    if(!await Geolocator.isLocationServiceEnabled())throw const _DispatchFailure('service');
    var permission=await Geolocator.checkPermission();
    if(!_live(generation))throw const _DispatchFailure('position');
    if(permission==LocationPermission.denied&&prompt){
      _permissionAttempted=true;
      permission=await Geolocator.requestPermission();
    }
    if(permission!=LocationPermission.whileInUse&&permission!=LocationPermission.always){
      throw const _DispatchFailure('permission');
    }
    if(!_live(generation))throw const _DispatchFailure('position');
    _permissionAttempted=true;
    return deligoReadGps(isActive: () => _live(generation),
      primaryBudget: const Duration(seconds: 8),
      fallbackBudget: const Duration(seconds: 6),
      fallbackAccuracy: deligoDispatchAccuracy,
      onPreview: (candidate) {
        if (!_live(generation)) return;
        final existing=_nearFix;
        if (existing!=null&&deligoCanPreview(existing,DateTime.now())&&existing.accuracy<candidate.accuracy) return;
        setState((){_nearFix=candidate;_lastGpsAccuracy=candidate.accuracy.ceil();});
        if(!_centered)_recenter();
      });
  }
  void _recenter(){
    final p=_point, fix=_visibleFix;
    if(_mapReady&&p!=null&&fix!=null){
      final zoom=fix.accuracy<=100?16.0:fix.accuracy<=1000?13.0:10.0;
      _map.move(p,zoom);_centered=true;
    }
  }
  Future<void> _tick({bool prompt=false})async{
    if(!mounted||!_foreground||!_sameOwner||_busy)return;
    // Do not request permissions from a web page without an explicit click.
    if(kIsWeb&&!prompt&&!_permissionAttempted)return;
    if(prompt&&kIsWeb)_permissionAttempted=true;
    final g=_generation;
    setState(()=>_busy=true);
    try{
      final previous=_visibleFix;
      final hadPreview=_nearFix!=null || (previous!=null&&previous.accuracy>deligoPreciseAccuracy);
      final fix=await _read(prompt,g);
      if(!_live(g))return;
      final improvedFromPreview=_nearFix!=null&&_nearFix!.accuracy>deligoPreciseAccuracy&&fix.accuracy<=deligoPreciseAccuracy;
      setState((){_fix=fix;_nearFix=null;_lastGpsAccuracy=fix.accuracy.ceil();if(_issue!='preferences')_issue=null;});
      if(!_centered||improvedFromPreview||(hadPreview&&fix.accuracy<=deligoPreciseAccuracy))_recenter();
      if(!_share)return;
      final issue=deligoPositionIssue(fix,now:DateTime.now(),maxAccuracy:deligoDispatchAccuracy);
      if(issue!=null)throw DeligoGpsFailure(issue,accuracyMeters:fix.accuracy.ceil());
      final Object? result;
      try {
        result=await _client.rpc('deligo_driver_dispatch_position',params:{
          'p_token':_token,
          'p_lat':double.parse(fix.latitude.toStringAsFixed(3)),
          'p_lon':double.parse(fix.longitude.toStringAsFixed(3)),
          'p_accuracy':fix.accuracy,
        }).timeout(const Duration(seconds:12));
      }catch(_){throw const _DispatchFailure('server');}
      if(result is! Map||result['result']!='published'||result['share_token'] is! String){
        final code=result is Map?result['result']:null;
        throw _DispatchFailure(code is String?code:'server');
      }
      final token=result['share_token'] as String;
      if(!_live(g)||!_share){await _revoke(token);return;}
      setState((){_token=token;_publishedAt=DateTime.now();});
      widget.onChanged();
    }catch(e){
      if(_live(g)){
        final code=e is DeligoGpsFailure?e.code:e is _DispatchFailure?e.code:
          e is LocationServiceDisabledException?'service':
          e is PermissionDeniedException?'permission':
          e is TimeoutException?'timeout':'server';
        final old=_token;_token=null;_publishedAt=null;
        // Keep a real local fix if only publishing failed. Never display a stale fix.
        setState((){
          if(_fix!=null&&deligoPositionIssue(_fix!,now:DateTime.now(),maxAccuracy:deligoDispatchAccuracy)!=null)_fix=null;
          if(e is DeligoGpsFailure || code=='service'||code=='permission'||code=='invalid_location'||code=='timeout'){
            _fix=null;
            _nearFix=e is DeligoGpsFailure?e.preview:null;
            _lastGpsAccuracy=e is DeligoGpsFailure?e.accuracyMeters:null;
          }
          _issue=code;
        });
        if(!_centered)_recenter();
        if(old!=null)await _revoke(old);
        if(mounted&&_share)widget.onChanged();
      }
    }finally{
      if(mounted){
        setState(()=>_busy=false);
        if(_foreground&&_sameOwner&&g!=_generation)unawaited(_tick());
      }
    }
  }

  Future<void> _setConsent(bool next)async{
    if(_savingConsent||_dialog||!_prefsReady||!_sameOwner)return;
    if(next){
      _dialog=true;
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(tr('البحث التلقائي عن الطلبات القريبة','Recherche automatique','Automatic nearby matching')),
        content:Text(tr(
          'عند تفعيل التوفر، نرسل موقعك المقرّب كل نحو 20 ثانية أثناء فتح التطبيق للبحث عن الطلبات. يحفظ الهاتف موافقتك لتبدأ المشاركة تلقائيًا في المرات القادمة. يمكنك إيقافها في أي وقت. لا تُشارك الإحداثيات الدقيقة ولا يعمل البحث في الخلفية.',
          'Si vous êtes disponible, votre position arrondie est envoyée environ toutes les 20 secondes au premier plan. Votre accord est mémorisé sur cet appareil et révocable. Aucun suivi en arrière-plan.',
          'While available, your rounded position is sent about every 20 seconds in the foreground. Consent is remembered on this device and can be revoked. No background tracking.')),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Annuler','Cancel'))),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('أوافق','Accepter','Agree'))),
        ],
      ));
      _dialog=false;
      if(!mounted||!_sameOwner||ok!=true)return;
    }
    if(!next){
      _stopPublication();
      setState(()=>_optedIn=false);
      widget.onChanged();
    }
    setState(()=>_savingConsent=true);
    try{
      final prefs=await SharedPreferences.getInstance();
      if(!mounted||!_sameOwner)return;
      final ok=await prefs.setBool(_prefKey,next);
      if(!ok)throw StateError('preference');
      if(!mounted||!_sameOwner)return;
      setState((){_optedIn=next;_issue=null;});
      if(next)unawaited(_tick(prompt:!_permissionAttempted));
    }catch(_){
      if(mounted)setState(()=>_issue='preferences');
    }finally{if(mounted)setState(()=>_savingConsent=false);}
  }
  @override void dispose(){
    _generation++;_foreground=false;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final token=_token;_token=null;
    if(token!=null)unawaited(_revoke(token));
    _map.dispose();
    super.dispose();
  }
  String _message(String code)=>switch(code){
    'service'=>tr('فعّل GPS ثم اضغط تحديد موقعي.','Activez la localisation.','Enable GPS, then locate me.'),
    'permission'=>tr('اسمح بالموقع الدقيق أثناء استخدام التطبيق.','Autorisez la position précise pendant l’utilisation.','Allow precise location while using the app.'),
    'invalid_location'=>tr('قراءة GPS غير صالحة؛ سنعيد المحاولة.','Position GPS non valide. Nouvelle tentative.','Invalid GPS reading. Retrying.'),
    'accuracy'=>tr('دقة GPS ${_lastGpsAccuracy==null?"غير متاحة":"$_lastGpsAccuracy م"}؛ البحث القريب يحتاج قراءة في حدود 1000 م.',
      'Précision GPS ${_lastGpsAccuracy==null?"indisponible":"$_lastGpsAccuracy m"} ; recherche jusqu’à 1000 m.',
      'GPS accuracy ${_lastGpsAccuracy==null?"unavailable":"$_lastGpsAccuracy m"}; nearby matching accepts up to 1000 m.'),
    'stale'=>tr('لا توجد قراءة GPS حديثة؛ نعيد المحاولة.','Position GPS ancienne. Nouvelle tentative.','No fresh GPS fix. Retrying.'),
    'outside'=>tr('الموقع خارج نطاق الخدمة التجريبية.','Position hors zone de test.','Location outside the test area.'),
    'unavailable'=>tr('خدمة GPS غير متاحة؛ تحقق من إذن الموقع الدقيق.','GPS indisponible. Vérifiez l’autorisation précise.','GPS unavailable. Check precise location permission.'),
    'timeout'=>tr('جارٍ انتظار GPS؛ جرّب في مكان مفتوح.','GPS en attente. Essayez à ciel ouvert.','Waiting for GPS; try outdoors.'),
    'stop_unconfirmed'=>tr('توقف الإرسال محليًا. تنتهي القراءة السابقة خلال 75 ثانية كحد أقصى.','Partage arrêté localement. Expiration sous 75 s.','Uploads stopped locally; last fix expires within 75 s.'),
    'preferences'=>tr('تعذر حفظ تفضيل البحث على الهاتف. تحقق منه قبل الخروج.','Préférence non enregistrée. Vérifiez-la avant de quitter.','Preference not saved. Check it before leaving.'),
    'expired'||'too_fast'=>tr('جارٍ إعادة الاتصال بالبحث القريب.','Reconnexion à la recherche.','Reconnecting to nearby matching.'),
    'not_available'||'has_active'||'disabled'||'not_approved'=>tr('البحث متوقف حسب حالة الحساب.','Recherche suspendue selon le compte.','Matching paused according to account status.'),
    _=>tr('تعذر تحديث الموقع؛ تحقق من الاتصال.','Mise à jour impossible. Vérifiez la connexion.','Location update failed; check the connection.'),
  };

  @override Widget build(BuildContext context){
    final visibleFix=_visibleFix;
    final point=visibleFix==null?null:LatLng(visibleFix.latitude,visibleFix.longitude);
    final precise=visibleFix!=null&&deligoPositionIssue(visibleFix,now:DateTime.now())==null;
    final matchable=visibleFix!=null&&deligoPositionIssue(visibleFix,now:DateTime.now(),maxAccuracy:deligoDispatchAccuracy)==null;
    final sharing=matchable&&_share&&_validPublication&&widget.locationReady;
    final title=Row(children:[
        const Icon(Icons.my_location,color:_green),const SizedBox(width:8),
        Expanded(child:Text(tr('موقعي الآن','Ma position','My location'),
          style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
        IconButton(onPressed:_busy?null:(){_centered=false;unawaited(_tick(prompt:true));},
          tooltip:tr('تحديد موقعي','Me localiser','Locate me'),icon:const Icon(Icons.gps_fixed)),
      ]);
      final map=ClipRRect(borderRadius:BorderRadius.circular(widget.immersive?0:14),child:SizedBox(height:widget.immersive?(MediaQuery.sizeOf(context).height*.39).clamp(260.0,400.0).toDouble():220,
          child:Directionality(textDirection:TextDirection.ltr,child:Stack(children:[
            FlutterMap(mapController:_map,options:MapOptions(
              initialCenter:point??_overview,initialZoom:point==null?5.0:precise?16.0:matchable?13.0:10.0,minZoom:4,maxZoom:18,
              onMapReady:(){_mapReady=true;_recenter();}),
              children:[                deligoTileLayer(geoapifyKey:_apiKey,bright:_mapBright,revision:_mapTileRevision,onDiagnostic:_reportDeligoTileDiagnostic,
                  packageName:'com.deligo.deligo_driver',onError:_onMapTileError),
                if(point!=null)MarkerLayer(markers:[Marker(point:point,width:44,height:44,
                  child:Container(decoration:BoxDecoration(color:precise?Colors.blue.shade700:Colors.orange.shade800,shape:BoxShape.circle,
                    border:Border.all(color:Colors.white,width:3)),
                    child:Padding(padding:const EdgeInsets.all(2),child:Image.asset('assets/deligo_launch/ride.png',
                      fit:BoxFit.contain,excludeFromSemantics:true,
                      errorBuilder:(_,error,stack)=>const Icon(Icons.directions_car,color:Colors.white,size:25)))))]),
              ]),
            Positioned(right:8,top:8,child:FloatingActionButton.small(heroTag:null,
              onPressed:point==null?null:_recenter,child:const Icon(Icons.my_location))),            Positioned(left:0,right:0,bottom:0,child:DeligoMapAttribution(language:widget.language,bright:_mapBright,
                  diagnostic:_mapDiagnostic,
                  onRetry:()=>setState((){_mapTileRevision++;_mapDiagnostic=null;_mapTileError=false;}),
                  onToggleStyle:()=>setState((){_mapBright=!_mapBright;_mapTileRevision++;_mapDiagnostic=null;_mapTileError=false;}))),
          ]))));
      final controls=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.immersive)title,
      if(_mapTileError)Text(deligoTileError(widget.language),style:const TextStyle(color:Color(0xFF9C382C),fontSize:13)),
      if(_busy&&point==null)const LinearProgressIndicator(),
      Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(
        visibleFix==null?tr('لا يوجد موقع GPS مؤكد حاليًا','Position GPS indisponible','No current GPS fix'):
          precise?tr('الموقع الحالي • دقة تقريبية ${visibleFix.accuracy.ceil()} م',
             'Position actuelle • précision estimée ${visibleFix.accuracy.ceil()} m',
             'Current location • estimated accuracy ${visibleFix.accuracy.ceil()} m'):
          (matchable?tr('موقع تقريبي • الدقة ${visibleFix.accuracy.ceil()} م • صالح للبحث القريب',
             'Position approximative • ${visibleFix.accuracy.ceil()} m • recherche possible',
             'Approximate location • ${visibleFix.accuracy.ceil()} m • eligible for nearby matching'):
          tr('موقع تقريبي • ${visibleFix.accuracy.ceil()} م • للعرض فقط، يحتاج البحث إلى قراءة أفضل',
             'Position approximative • ${visibleFix.accuracy.ceil()} m • affichage seulement',
             'Approximate location • ${visibleFix.accuracy.ceil()} m • display only')),
        style:TextStyle(color:point==null?Colors.grey.shade700:precise?_green:Colors.orange.shade800,fontWeight:FontWeight.w600))),
      if(_issue!=null)Text(_message(_issue!),style:const TextStyle(color:Color(0xFF9C382C),fontSize:13)),
      if(!kIsWeb&&(_issue=='permission'||_issue=='service'))
        TextButton.icon(onPressed:()async{
          try{
            if(_issue=='permission'){await Geolocator.openAppSettings();}
            else{await Geolocator.openLocationSettings();}
          }catch(_){}
        },icon:const Icon(Icons.settings_outlined),
          label:Text(tr('إعدادات الموقع','Réglages de localisation','Location settings'))),
      if(widget.nearbyEnabled||_optedIn)...[
        const Divider(),
        SwitchListTile(contentPadding:EdgeInsets.zero,
          title:Text(tr('البحث التلقائي عن الطلبات القريبة','Recherche automatique','Auto nearby matching')),
          subtitle:Text(sharing?(precise?tr('البحث نشط','Recherche active','Matching active'):
            tr('البحث نشط بموقع تقريبي','Recherche active avec position approximative','Matching active with approximate location')):
            !widget.canMatch?tr('يبدأ عند التوفر وعدم وجود رحلة جارية','Démarre si disponible et sans course','Starts when available and idle'):
            _optedIn?tr('في انتظار الموقع أو الاتصال','En attente du GPS ou du réseau','Waiting for location or connection'):
            tr('فعّله مرة واحدة للبدء تلقائيًا','Autorisez une fois pour démarrer automatiquement','Allow once for automatic matching')),
          value:_optedIn,onChanged:!_prefsReady||_savingConsent?null:_setConsent),
        if(widget.nearbyEnabled)Text(tr('نطاق البحث ${widget.initialKm}–${widget.maxKm} كم (مسافة جوية تقريبية).',
          'Rayon ${widget.initialKm}–${widget.maxKm} km à vol d’oiseau.',
          'Search radius ${widget.initialKm}–${widget.maxKm} km, straight-line.'),style:const TextStyle(fontSize:12)),
      ],
      if(!widget.nearbyEnabled)Text(tr('البحث الجغرافي معطّل في لوحة المدير.','Recherche géographique désactivée par l’administrateur.','Geographic matching disabled by admin.'),style:const TextStyle(fontSize:12)),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!widget.immersive)title,
      map,
      if(widget.immersive)const SizedBox(height:8),
      if(widget.afterMap!=null)widget.afterMap!,
      if(widget.immersive)Container(margin:const EdgeInsets.symmetric(horizontal:12),padding:const EdgeInsets.all(14),
        decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(20)),child:controls)
      else controls,
    ]);
  }
}
