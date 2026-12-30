import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _nonce(){
  final r=Random.secure(),b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final s=b.map((i)=>i.toRadixString(16).padLeft(2,'0')).join();
  return '${s.substring(0,8)}-${s.substring(8,12)}-${s.substring(12,16)}-${s.substring(16,20)}-${s.substring(20)}';
}

class TripChatButton extends StatelessWidget {
  const TripChatButton({super.key,required this.assignmentId,required this.language});
  final String assignmentId;
  final int language;
  String tr(String ar,String fr,String en)=>[ar,fr,en][language];
  @override Widget build(BuildContext context)=>OutlinedButton.icon(
    icon:const Icon(Icons.chat_bubble_outline),
    label:Text(tr('المحادثة','Discussion','Chat')),
    onPressed:(){
      final owner=Supabase.instance.client.auth.currentUser?.id;
      if(owner==null)return;
      showDialog<void>(context:context,builder:(ctx)=>Directionality(
        textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
        child:_TripChatDialog(owner:owner,assignmentId:assignmentId,language:language),
      ));
    });
}

class _TripChatDialog extends StatefulWidget {
  const _TripChatDialog({required this.owner,required this.assignmentId,required this.language});
  final String owner,assignmentId;
  final int language;
  @override State<_TripChatDialog> createState()=>_TripChatDialogState();
}
class _TripChatDialogState extends State<_TripChatDialog> with WidgetsBindingObserver {
  final _client=Supabase.instance.client;
  final _text=TextEditingController();
  final _scroll=ScrollController();
  late final Timer _timer;
  bool _visible=true,_loading=false,_sending=false,_closed=false,_ready=false;
  int _generation=0;
  String? _issue,_pendingText,_pendingNonce;
  List<Map<String,dynamic>> _rows=[];
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  bool get _owner=>_client.auth.currentUser?.id==widget.owner;
  bool _live(int g)=>mounted&&_owner&&_visible&&g==_generation;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible=WidgetsBinding.instance.lifecycleState==null||WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    _timer=Timer.periodic(const Duration(seconds:4),(_)=>_load());
    unawaited(_load());
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.inactive)return;
    final next=state==AppLifecycleState.resumed;
    if(next==_visible)return;
    _visible=next;_generation++;
    if(mounted)setState((){_rows=[];_ready=false;});
    if(next)unawaited(_load());
  }
  Future<void> _load()async{
    if(!mounted||!_visible||!_owner||_loading||_closed)return;
    final g=_generation;
    setState(()=>_loading=true);
    try{
      final result=await _client.rpc('deligo_trip_chat_read_and_mark',params:{'p_assignment':widget.assignmentId})
        .timeout(const Duration(seconds:10));
      if(!_live(g))return;
      if(result is! Map)throw const FormatException('chat');
      if(result['result']=='closed'){
        setState((){_closed=true;_rows=[];_ready=false;_issue=null;});return;
      }
      if(result['result']!='ok'||result['items'] is! List)throw const FormatException('chat');
      final list=result['items'] as List;
      if(list.length>100)throw const FormatException('chat limit');
      final rows=<Map<String,dynamic>>[];
      for(final item in list){
        if(item is! Map||item['id'] is! String||item['own'] is! bool||item['body'] is! String||
          (item['body'] as String).runes.length>400)throw const FormatException('chat item');
        rows.add(Map<String,dynamic>.from(item));
      }
      final changed=rows.length!=_rows.length||rows.isNotEmpty&&_rows.isNotEmpty&&rows.last['id']!=_rows.last['id'];
      final nearEnd=!_scroll.hasClients||_scroll.position.maxScrollExtent-_scroll.position.pixels<100;
      setState((){_rows=rows;_ready=true;if(_issue=='network')_issue=null;});
      if(changed&&nearEnd)WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted&&_scroll.hasClients)_scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }catch(_){
      if(_live(g))setState((){_rows=[];_ready=false;_issue='network';});
    }finally{
      if(mounted){
        setState(()=>_loading=false);
        if(_visible&&g!=_generation)unawaited(_load());
      }
    }
  }
  Future<void> _send()async{
    if(_sending||_closed||!_ready||!_owner||!_visible)return;
    final body=_text.text.trim();
    if(body.isEmpty||body.runes.length>400)return;
    final id=_pendingText==body?_pendingNonce??_nonce():_nonce();
    _pendingText=body;_pendingNonce=id;
    final g=_generation;
    setState((){_sending=true;_issue=null;});
    try{
      final result=await _client.rpc('deligo_trip_chat_send',params:{
        'p_assignment':widget.assignmentId,'p_client_id':id,'p_body':body,
      }).timeout(const Duration(seconds:10));
      if(!_live(g))return;
      if(result=='sent'){
        if(_text.text.trim()==body)_text.clear();
        _pendingText=null;_pendingNonce=null;
        await _load();
      }else if(result=='closed'){
        setState((){_ready=false;_closed=true;_rows=[];});
      }else{
        setState(()=>_issue=result is String?result:'network');
      }
    }catch(_){if(_live(g))setState(()=>_issue='unconfirmed');}
    finally{if(mounted)setState(()=>_sending=false);}
  }
  String _messageTime(Object? raw){
    final d=raw is String?DateTime.tryParse(raw)?.toLocal():null;
    return d==null?'':'${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }
  String _error(String code)=>switch(code){
    'limit'=>tr('بلغت المحادثة حد 100 رسالة. استخدم الاتصال.','Limite de 100 messages. Appelez si besoin.','100-message limit. Call if needed.'),
    'slow_down'=>tr('انتظر ثانية قبل الإرسال.','Attendez une seconde.','Wait one second.'),
    'invalid_message'=>tr('اكتب رسالة قصيرة بسطر واحد.','Saisissez un message court sur une ligne.','Enter a short single-line message.'),
    'unconfirmed'=>tr('لم يتأكد الإرسال. يمكنك إعادة المحاولة بنفس النص دون تكراره.','Envoi non confirmé. Réessayez le même texte.','Send unconfirmed. Retry the same text without duplication.'),
    _=>tr('تعذر تحديث المحادثة.','Discussion indisponible.','Chat unavailable.'),
  };
  @override void dispose(){
    _generation++;_timer.cancel();WidgetsBinding.instance.removeObserver(this);
    _text.dispose();_scroll.dispose();_rows=[];super.dispose();
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Row(children:[const Icon(Icons.chat_bubble_outline,color:Color(0xFF075F54)),const SizedBox(width:8),
      Expanded(child:Text(tr('محادثة الطلب','Discussion de la demande','Trip chat'))),
      IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))]),
    content:SizedBox(width:420,height:MediaQuery.sizeOf(context).height*.45,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(tr('متاحة أثناء الطلب المقبول فقط. تُحذف الرسائل عند إغلاق التعيين.',
          'Pendant la demande acceptée uniquement. Messages supprimés à la clôture.',
          'Active accepted assignment only. Messages deleted when the assignment closes.'),
          style:const TextStyle(fontSize:12)),
        if(_loading&&!_ready)const LinearProgressIndicator(),
        if(_closed)Padding(padding:const EdgeInsets.all(8),child:Text(tr('انتهت هذه المحادثة.','Discussion terminée.','Chat closed.'))),
        if(_issue!=null)Text(_error(_issue!),style:const TextStyle(color:Color(0xFF9C382C),fontSize:12)),
        if(_ready&&_rows.isEmpty)Text(tr('لا توجد رسائل؛ ابدأ المحادثة.','Aucun message ; commencez la discussion.','No messages yet; start the chat.'),style:const TextStyle(color:Color(0xFF52645E))),
        Expanded(child:ListView(controller:_scroll,padding:const EdgeInsets.symmetric(vertical:8),children:[
          for(final row in _rows)Align(alignment:row['own']==true?AlignmentDirectional.centerEnd:AlignmentDirectional.centerStart,
            child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(10),
              constraints:const BoxConstraints(maxWidth:280),
              decoration:BoxDecoration(color:row['own']==true?const Color(0xFFD5EEE3):const Color(0xFFF0F2F1),
                borderRadius:BorderRadius.circular(15)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
                  Text(row['body'] as String),
                  if(_messageTime(row['sent_at']).isNotEmpty)Text(_messageTime(row['sent_at']),style:const TextStyle(fontSize:10,color:Color(0xFF52645E))),
                ]))),
        ])),
        Row(children:[
          Expanded(child:TextField(controller:_text,enabled:_ready&&!_closed&&!_sending,maxLength:400,
            textInputAction:TextInputAction.send,onSubmitted:(_)=>_send(),
            decoration:InputDecoration(hintText:tr('اكتب رسالة','Écrire','Message'),counterText:'',border:const OutlineInputBorder()))),
          IconButton(onPressed:_ready&&!_closed&&!_sending?_send:null,icon:const Icon(Icons.send),tooltip:tr('إرسال','Envoyer','Send')),
        ]),
      ])),
    actions:[TextButton(onPressed:_loading||_closed?null:_load,child:Text(tr('تحديث','Actualiser','Refresh')))],
  );
}
