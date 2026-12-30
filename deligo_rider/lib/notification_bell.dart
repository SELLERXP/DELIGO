import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _green=Color(0xFF075F54);
const _muted=Color(0xFF52645E);
const _red=Color(0xFF9C382C);
String _tr(int language,String ar,String fr,String en)=>[ar,fr,en][language];

/// Persistent in-app events; the notification itself never performs an order action.
class DeligoNotice {
  const DeligoNotice({required this.id,required this.event,required this.createdAt,
    this.service,this.requestId,this.readAt});
  final String id,event;
  final String? service,requestId;
  final DateTime createdAt;
  final DateTime? readAt;
  bool get unread=>readAt==null;
  bool get parcel=>service=='parcel';
  bool get food=>service=='food';
  bool get special=>service=='special';

  factory DeligoNotice.fromJson(Object? value){
    if(value is! Map||value['id'] is! String||value['event_type'] is! String||value['created_at'] is! String){
      throw const FormatException('Invalid notification');
    }
    final service=value['service_kind'];
    final request=value['request_id'];
    final read=value['read_at'];
    if((service!=null&&service!='ride'&&service!='parcel'&&service!='food'&&service!='special')||
        (request!=null&&request is! String)||(read!=null&&read is! String)||
        ((service==null)!=(request==null))){
      throw const FormatException('Invalid notification metadata');
    }
    return DeligoNotice(id:value['id'] as String,event:value['event_type'] as String,
      service:service as String?,requestId:request as String?,
      createdAt:DateTime.parse(value['created_at'] as String),
      readAt:read==null?null:DateTime.parse(read as String));
  }
  String title(int lang,String role){
    String tr(String ar,String fr,String en)=>_tr(lang,ar,fr,en);
    if(special){
      return switch(event){
        'new_offer'=>tr('طلب خدمة إضافية جديد','Nouvelle demande de service','New service request'),
        'accepted'=>tr('تم قبول الخدمة','Service accepté','Service accepted'),
        'in_progress'=>tr('بدأت الخدمة','Service en cours','Service started'),
        'completed'=>tr('اكتملت الخدمة','Service terminé','Service completed'),
        'cancelled'=>tr('تم إنهاء طلب الخدمة','Demande de service clôturée','Service request closed'),
        _=>tr('تحديث طلب خدمة إضافية','Mise à jour du service','Service request update'),
      };
    }
    switch(event){
      case 'chat_message':return tr('رسالة جديدة في المحادثة','Nouveau message dans la discussion','New chat message');
      case 'request_saved':return food?tr('طلب الطعام جاهز للتوصيل','Repas prêt pour livraison','Food ready for delivery'):parcel?tr('تم حفظ طلب الطرد','Colis enregistré','Parcel request saved'):tr('تم حفظ طلب الرحلة','Course enregistrée','Ride request saved');
      case 'new_offer':return food?tr('طلب توصيل طعام جديد','Nouvelle livraison repas','New food delivery'):parcel?tr('طلب توصيل جديد','Nouvelle livraison','New delivery request'):tr('طلب رحلة جديد','Nouvelle course','New ride request');
      case 'accepted':return food?tr('تم قبول توصيل الطعام','Livraison repas acceptée','Food delivery accepted'):parcel?tr('تم قبول التوصيل','Livraison acceptée','Delivery accepted'):tr('تم قبول الرحلة','Course acceptée','Ride accepted');
      case 'arrived':return food?tr('وصل السائق إلى المطعم','Chauffeur au restaurant','Driver at restaurant'):parcel?tr('وصل السائق لاستلام الطرد','Chauffeur arrivé pour collecte','Driver at parcel pickup'):tr('وصل السائق إلى مكان الانطلاق','Chauffeur arrivé','Driver arrived');
      case 'in_progress':return food?tr('تم استلام الطعام','Repas collecté','Food picked up'):parcel?tr('تم استلام الطرد','Colis collecté','Parcel picked up'):tr('بدأت الرحلة','Course démarrée','Ride started');
      case 'completed':return food?tr('تم توصيل الطعام تجريبيًا','Repas livré (test)','Food delivered (test)'):parcel?tr('تم تسليم الطرد تجريبيًا','Colis livré (test)','Parcel delivered (test)'):tr('اكتملت الرحلة التجريبية','Course test terminée','Test ride completed');
      case 'released':return role=='rider'?tr('أعيد الطلب إلى الانتظار','Demande remise en attente','Request returned to waiting'):tr('تم تحرير الطلب','Demande libérée','Request released');
      case 'cancelled':return tr('تم إلغاء الطلب','Demande annulée','Request cancelled');
      case 'ended_early':return food?tr('انتهى توصيل الطعام دون تسليم','Livraison repas interrompue','Food delivery ended early'):parcel?tr('انتهى التوصيل دون تسليم','Livraison interrompue','Delivery ended without handoff'):tr('انتهت الرحلة مبكرًا','Fin anticipée','Ride ended early');
      case 'application_waiting':return tr('طلب اعتماد سائق جديد','Nouvelle demande chauffeur','New driver application');
      case 'application_submitted':return tr('مستندات تجريبية بانتظار المراجعة','Documents de test à vérifier','Demo documents awaiting review');
      case 'upload_allowed':return tr('يمكنك رفع المستندات التجريبية','Envoi de documents autorisé','Demo document upload enabled');
      case 'account_approved':return tr('تم اعتماد حسابك','Compte approuvé','Account approved');
      case 'account_enabled':return tr('تم تفعيل حسابك','Compte activé','Account enabled');
      case 'account_disabled':return tr('تم تعطيل حسابك','Compte désactivé','Account disabled');
      case 'application_rejected':return tr('لم يتم اعتماد الطلب','Demande refusée','Application rejected');
      default:return tr('تحديث جديد','Nouvelle mise à jour','New update');
    }
  }
  IconData get icon=>switch(event){
    'new_offer'||'request_saved'=>special?Icons.work_outline:food?Icons.restaurant:parcel?Icons.inventory_2_outlined:Icons.route_outlined,
    'chat_message'=>Icons.chat_bubble_outline,
    'arrived'=>Icons.location_on_outlined,
    'in_progress'=>Icons.play_circle_outline,
    'completed'||'accepted'||'account_approved'||'account_enabled'=>Icons.check_circle_outline,
    'cancelled'||'ended_early'||'account_disabled'||'application_rejected'=>Icons.info_outline,
    'application_submitted'||'application_waiting'||'upload_allowed'=>Icons.assignment_outlined,
    _=>Icons.notifications_none_rounded,
  };
  bool get negative=>['cancelled','ended_early','account_disabled','application_rejected'].contains(event);
}

class _InboxData {
  const _InboxData({this.items=const [],this.loading=false,this.failed=false,this.marking=false});
  final List<DeligoNotice> items;
  final bool loading,failed,marking;
  int get unread=>items.where((n)=>n.unread).length;
  _InboxData copy({List<DeligoNotice>? items,bool? loading,bool? failed,bool? marking})=>
    _InboxData(items:items??this.items,loading:loading??this.loading,failed:failed??this.failed,marking:marking??this.marking);
}

/// Same component in the three apps. Realtime is only a refresh signal; the
/// UI always loads records under RLS using the actual signed-in user's session.
/// A slow poll recovers missed events or a disconnected WebSocket.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key,required this.role,required this.language,this.navLabel});
  final String? navLabel;
  final String role;
  final int language;
  @override
  State<NotificationBell> createState()=>_NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> with WidgetsBindingObserver {
  final _client=Supabase.instance.client;
  late final String? _ownerId=_client.auth.currentUser?.id;
  final _data=ValueNotifier<_InboxData>(const _InboxData(loading:true));
  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _auth;
  Timer? _poll;
  bool _visible=true,_loading=false,_queued=false,_loaded=false,_dialogOpen=false,_disposed=false;
  Set<String> _known={};
  int _generation=0;
  String tr(String ar,String fr,String en)=>_tr(widget.language,ar,fr,en);
  bool get _sameUser=>!_disposed&&_ownerId!=null&&_client.auth.currentUser?.id==_ownerId;
  bool get _canLoad=>mounted&&_sameUser&&_visible;

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state=WidgetsBinding.instance.lifecycleState;
    _visible=state==null||state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    _auth=_client.auth.onAuthStateChange.listen((_) {
      if(!_sameUser){
        _generation++;
        _loaded=false;_known={};_loading=false;_queued=false;
        if(!_disposed)_data.value=const _InboxData();
        _disconnect();
      }
    },onError:(_){});
    if(_sameUser&&_visible)_connect();
  }

  void _connect(){
    if(!_canLoad)return;
    _poll??=Timer.periodic(const Duration(seconds:25),(_)=>unawaited(_refresh()));
    if(_channel==null){
      try{
        // Unique local name avoids a conflict if another app role is open.
        final channel=_client.channel('deligo-notices-${widget.role}-${_ownerId!}-${identityHashCode(this)}');
        final filter=PostgresChangeFilter(type:PostgresChangeFilterType.eq,column:'recipient_id',value:_ownerId);
        channel.onPostgresChanges(event:PostgresChangeEvent.insert,schema:'public',
          table:'deligo_test_notifications',filter:filter,callback:(_)=>unawaited(_refresh()));
        channel.onPostgresChanges(event:PostgresChangeEvent.update,schema:'public',
          table:'deligo_test_notifications',filter:filter,callback:(_)=>unawaited(_refresh()));
        _channel=channel;
        channel.subscribe();
      }catch(_){
        // Realtime may be disabled/unavailable; the poll and manual refresh work.
      }
    }
    unawaited(_refresh());
  }
  Future<void> _remove(RealtimeChannel channel) async {
    try{await _client.removeChannel(channel);}catch(_){}
  }
  void _disconnect(){
    _poll?.cancel();_poll=null;
    final old=_channel;_channel=null;
    if(old!=null)unawaited(_remove(old));
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    final next=state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    if(next==_visible)return;
    _visible=next;
    if(_visible){
      _connect();
    }else{
      _generation++;
      _loading=false;_queued=false;
      _known={};_loaded=false;
      _data.value=const _InboxData(loading:true);
      _disconnect();
    }
  }
  @override
  void dispose(){
    _disposed=true;_generation++;
    WidgetsBinding.instance.removeObserver(this);
    _auth?.cancel();
    _disconnect();
    // A dialog can temporarily outlive its AppBar on sign-out. Its auth
    // StreamBuilder hides old data; dispose the shared notifier when it closes.
    if(!_dialogOpen)_data.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if(!_canLoad)return;
    if(_loading||_data.value.marking){_queued=true;return;}
    final generation=++_generation;
    _loading=true;
    _data.value=_data.value.copy(loading:true,failed:false);
    try{
      final result=await _client.from('deligo_test_notifications')
        .select('id,event_type,service_kind,request_id,created_at,read_at')
        .eq('recipient_id',_ownerId!).eq('recipient_role',widget.role)
        .order('created_at',ascending:false).order('id',ascending:false).limit(50)
        .timeout(const Duration(seconds:12));
      final items=List<DeligoNotice>.unmodifiable(result.map(DeligoNotice.fromJson));
      if(!_canLoad||generation!=_generation)return;
      final fresh=_loaded?items.where((n)=>n.unread&&!_known.contains(n.id)).toList():<DeligoNotice>[];
      _known=items.map((n)=>n.id).toSet();
      _loaded=true;
      _data.value=_InboxData(items:items);
      if(fresh.isNotEmpty&&!_dialogOpen){
        // Only newly fetched events after first load; no toast storm on login.
        final messenger=ScaffoldMessenger.maybeOf(context);
        if(messenger!=null){
          messenger.showSnackBar(SnackBar(duration:const Duration(seconds:3),
            content:Text(fresh.length==1?fresh.first.title(widget.language,widget.role):
              tr('لديك ${fresh.length} إشعارات جديدة','${fresh.length} nouvelles notifications','${fresh.length} new notifications'))));
        }
      }
    }catch(_){
      if(_canLoad&&generation==_generation){
        // Do not display stale private data as verified after a failed refresh.
        _known={};_loaded=false;
        _data.value=const _InboxData(failed:true);
      }
    }finally{
      if(mounted&&generation==_generation){
        _loading=false;
        if(_queued){_queued=false;unawaited(_refresh());}
      }
    }
  }

  Future<void> _mark(List<String> ids) async {
    if(!_canLoad||ids.isEmpty||ids.length>50||_data.value.marking||_loading)return;
    final generation=++_generation;
    _data.value=_data.value.copy(marking:true);
    try{
      final result=await _client.rpc('deligo_mark_test_notifications_read',
        params:{'p_role':widget.role,'p_ids':ids}).timeout(const Duration(seconds:12));
      if(result is! num||result<0||result>ids.length)throw const FormatException('Invalid mark-read result');
    }catch(_){
      // No optimistic read status. Re-fetch the database after any ambiguity.
      if(_canLoad&&generation==_generation){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content:Text(tr('تعذر تأكيد القراءة، سيتم تحديث القائمة.','Lecture non confirmée. Actualisation.','Read status not confirmed; refreshing.'))));
      }
    }finally{
      if(_canLoad&&generation==_generation){
        _data.value=_data.value.copy(marking:false);
        _queued=false;
        await _refresh();
      }
    }
  }

  String _date(DateTime dt){
    final d=dt.toLocal();
    String pad(int n)=>n.toString().padLeft(2,'0');
    return '${pad(d.day)}/${pad(d.month)} ${pad(d.hour)}:${pad(d.minute)}';
  }
  Widget _notice(DeligoNotice n,bool busy){
    final color=n.negative?_red:_green;
    final ref=n.requestId;
    return Card(
      elevation:0,color:n.unread?const Color(0xFFE1F1E9):const Color(0xFFF5F7F5),
      margin:const EdgeInsets.only(bottom:8),
      child:ListTile(
        leading:Icon(n.icon,color:color),
        title:Text(n.title(widget.language,widget.role),style:TextStyle(fontWeight:n.unread?FontWeight.w800:FontWeight.w500,fontSize:14)),
        subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(ref!=null)Text('#${ref.length>8?ref.substring(0,8):ref}',textDirection:TextDirection.ltr),
          Text(_date(n.createdAt),style:const TextStyle(color:_muted,fontSize:12)),
        ]),
        trailing:n.unread?IconButton(
          tooltip:tr('تحديد كمقروء','Marquer comme lu','Mark as read'),
          icon:const Icon(Icons.mark_email_read_outlined,color:_green),
          onPressed:busy?null:()=>_mark([n.id]),
        ):const Icon(Icons.done,color:_muted,size:18),
      ),
    );
  }

  Future<void> _open() async {
    if(!_sameUser||_dialogOpen)return;
    _dialogOpen=true;
    final language=widget.language;
    String tr(String ar,String fr,String en)=>_tr(language,ar,fr,en);
    unawaited(_refresh());
    try{
      await showDialog<void>(context:context,builder:(dialogContext)=>Directionality(
        textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
        child:StreamBuilder<AuthState>(
          stream:_client.auth.onAuthStateChange,
          builder:(context,auth)=>ValueListenableBuilder<_InboxData>(
            valueListenable:_data,
            builder:(context,state,_) {
              // A modal may remain open while an auth session is revoked.
              if(!_sameUser)return AlertDialog(
                title:Text(tr('الإشعارات','Notifications','Notifications')),
                content:Text(tr('انتهت الجلسة.','Session terminée.','Session ended.')),
                actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:Text(tr('إغلاق','Fermer','Close')))],
              );
              final busy=state.loading||state.marking||_loading;
              final unseen=state.items.where((n)=>n.unread).map((n)=>n.id).toList();
              final height=math.min(410.0,MediaQuery.sizeOf(context).height*.48);
              return AlertDialog(
                title:Row(children:[
                  const Icon(Icons.notifications_outlined,color:_green),
                  const SizedBox(width:8),
                  Expanded(child:Text(tr('الإشعارات','Notifications','Notifications'))),
                  Text('${state.unread}',style:const TextStyle(color:_green,fontWeight:FontWeight.w800)),
                ]),
                content:SizedBox(width:460,height:height,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  Text(tr('آخر 50 إشعارًا · اختبار فقط','50 dernières notifications · Test','Latest 50 notifications · Test'),
                    style:const TextStyle(color:_muted,fontSize:12)),
                  if(state.marking||state.loading)const LinearProgressIndicator(),
                  const SizedBox(height:8),
                  if(state.failed)Expanded(child:Center(child:Text(tr(
                    'تعذر تحميل الإشعارات. تحقق من الاتصال أو SQL 0014 ثم حدّث القائمة.',
                    'Notifications indisponibles. Vérifiez la connexion ou SQL 0014.',
                    'Notifications unavailable. Check connection or SQL 0014 and refresh.'),style:const TextStyle(color:_red))))
                  else if(state.loading&&state.items.isEmpty)const Expanded(child:Center(child:CircularProgressIndicator()))
                  else if(state.items.isEmpty)Expanded(child:Center(child:Text(tr('لا توجد إشعارات بعد.','Aucune notification.','No notifications yet.'))))
                  else Expanded(child:ListView.builder(itemCount:state.items.length,
                    itemBuilder:(context,index)=>_notice(state.items[index],busy))),
                  const SizedBox(height:8),
                  Text(tr('الإشعارات سجل للأحداث؛ تحقق من حالة الطلب الحالية قبل اتخاذ أي إجراء.',
                    'Historique des événements : vérifiez le statut actuel avant toute action.',
                    'Event history: check the current request status before acting.'),
                    style:const TextStyle(color:_muted,fontSize:12)),
                ])),
                actions:[
                  IconButton(tooltip:tr('تحديث','Actualiser','Refresh'),onPressed:busy?null:()=>_refresh(),icon:const Icon(Icons.refresh)),
                  TextButton(onPressed:busy||unseen.isEmpty?null:()=>_mark(unseen),
                    child:Text(tr('تحديد المعروض كمقروء','Marquer affichés comme lus','Mark displayed read'))),
                  TextButton(onPressed:()=>Navigator.pop(dialogContext),child:Text(tr('إغلاق','Fermer','Close'))),
                ],
              );
            },
          ),
        ),
      ));
    }finally{
      _dialogOpen=false;
      if(_disposed){_data.dispose();}
      else if(mounted){unawaited(_refresh());}
    }
  }

  @override
  Widget build(BuildContext context)=>ValueListenableBuilder<_InboxData>(
    valueListenable:_data,builder:(context,state,_){
      final icon=Stack(clipBehavior:Clip.none,children:[
        Icon(state.unread>0?Icons.notifications_active_outlined:Icons.notifications_none_rounded,color:_green),
        if(state.unread>0)PositionedDirectional(top:-7,end:-8,child:Container(
          padding:const EdgeInsets.symmetric(horizontal:4,vertical:1),
          decoration:BoxDecoration(color:_red,borderRadius:BorderRadius.circular(10),border:Border.all(color:Colors.white)),
          child:Text('${state.unread}',style:const TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.w800)),
        )),
        if(state.failed)const PositionedDirectional(top:-3,end:-3,child:Icon(Icons.error_outline,size:12,color:_red)),
      ]);
      if(widget.navLabel!=null)return InkWell(onTap:_sameUser?_open:null,child:SizedBox(height:66,child:Column(
        mainAxisAlignment:MainAxisAlignment.center,children:[icon,const SizedBox(height:5),
          Text(widget.navLabel!,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,fontWeight:FontWeight.w500)),
          const SizedBox(height:8),
        ],
      )));
      return IconButton(tooltip:tr('الإشعارات (${state.unread})','Notifications (${state.unread})','Notifications (${state.unread})'),onPressed:_sameUser?_open:null,icon:icon);
    },
  );
}
