import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String foodText(int l,String ar,String fr,String en)=>l==1?fr:l==2?en:ar;
List<Map<String,dynamic>> foodOrderExtras(Map<String,dynamic> i)=>i['addons'] is List?foodList(i['addons']):[];
Map<String,dynamic> foodMap(Object? x){
  if(x is! Map)throw const FormatException('Invalid order');
  return Map<String,dynamic>.from(x);
}
List<Map<String,dynamic>> foodList(Object? x){
  if(x is! List)throw const FormatException('Invalid list');
  return x.map(foodMap).toList();
}
// Edge Functions return a JSON error envelope for non-2xx responses. Never
// display arbitrary server details (which may contain implementation data).
String foodQuoteFailureCode(Object? details,int status){
  final code=details is Map?details['error']:null;
  const known={'invalid_cart','invalid_request','route_unavailable','food_schema_unavailable','database_error','server_not_configured','sign_in_required'};
  if(code is String&&known.contains(code))return code;
  return status==401?'sign_in_required':'unknown';
}
String foodResult(int l,Object? result)=>switch(result){
  'updated'=>foodText(l,'تم تأكيد العملية','Opération confirmée','Confirmed'),
  'no_change'=>foodText(l,'تم حفظ التقييم سابقًا','Note déjà enregistrée','Rating already saved'),
  'ratings_disabled'=>foodText(l,'التقييمات معطّلة','Notes désactivées','Ratings disabled'),
  'coupon_unavailable'=>foodText(l,'الكوبون غير متاح لهذا الطلب أو انتهت صلاحيته.','Code indisponible pour cette commande.','Coupon unavailable for this order.'),
  'coupon_changed'=>foodText(l,'تغير الكوبون أو نفدت استعمالاته. أزله أو اطلب عرضًا جديدًا.','Code modifié ou épuisé. Retirez-le ou demandez un nouveau devis.','Coupon changed or exhausted. Remove it or get a new quote.'),
  'coupon_limit'=>foodText(l,'بلغت حد محاولات الكوبون. يمكنك المتابعة بدونه.','Limite de tentatives atteinte. Continuez sans code.','Coupon attempt limit reached. Continue without it.'),
  'ordering_disabled'=>foodText(l,'الطلبات غير مفعّلة','Commandes désactivées','Ordering disabled'),
  'restaurant_closed'=>foodText(l,'المطعم غير متاح الآن','Restaurant indisponible','Restaurant unavailable'),
  'too_far'=>foodText(l,'عنوانك خارج نطاق التوصيل','Adresse hors zone','Destination outside delivery zone'),
  'route_unavailable'=>foodText(l,'تعذر إيجاد طريق للتوصيل. تحقق من موقع المطعم ومكان التسليم على طريق فعلي.','Itinéraire indisponible. Vérifiez les deux positions sur une voie accessible.','Delivery route unavailable. Check that both locations are near an accessible road.'),
  'food_schema_unavailable'||'database_error'=>foodText(l,'خدمة الطلبات غير متاحة من قاعدة البيانات. تواصل مع الإدارة.','Service de commande indisponible. Contactez le gestionnaire.','Order backend unavailable. Contact the administrator.'),
  'server_not_configured'=>foodText(l,'إعدادات خدمة حساب التوصيل غير مكتملة. تواصل مع الإدارة.','Service de calcul de livraison non configuré.','Delivery pricing service is not configured.'),
  'sign_in_required'=>foodText(l,'سجل الدخول بحساب مؤكد لطلب الوجبات.','Connectez-vous avec un compte confirmé.','Sign in with a confirmed account to order.'),
  'invalid_cart'||'invalid_request'=>foodText(l,'السلة غير صالحة. راجع الكميات والوجبات المتاحة.','Panier invalide. Vérifiez quantités et disponibilité.','Invalid cart. Check quantities and meal availability.'),
  'not_allowed'=>foodText(l,'الحساب غير مخول للطلب. تحقق من تسجيل دخولك واعتمادك.','Compte non autorisé à commander.','Account is not authorized to order.'),
  'invalid_destination'=>foodText(l,'حدد مكان تسليم مختلفًا','Choisissez une autre destination','Choose a different destination'),
  'version_changed'||'menu_changed'||'quote_expired'=>foodText(l,'تغيرت القائمة أو التعريفة أو انتهى العرض. اطلب سعرًا جديدًا.','Menu, tarif ou devis modifié/expiré. Demandez un nouveau devis.','Menu, tariff or quote changed/expired. Get a new quote.'),
  'limit_reached'=>foodText(l,'بلغت حد الطلبات التجريبية','Limite de test atteinte','Test limit reached'),
  'invalid_transition'=>foodText(l,'تغيرت حالة الطلب. حدّث القائمة.','Actualisez la commande.','Order changed. Refresh the list.'),
  _=>foodText(l,'لم يتم تأكيد العملية. تحقق من الاتصال والصلاحية.','Opération non confirmée. Vérifiez connexion et accès.','Operation not confirmed. Check connection and access.'),
};
String foodStatus(int l,Map<String,dynamic> o){
  String t(String a,String f,String e)=>foodText(l,a,f,e);
  return switch(o['status']){
    'quoted'=>t('عرض السعر','Devis','Quote'),
    'submitted'=>t('بانتظار قبول المطعم','En attente du restaurant','Awaiting restaurant'),
    'accepted'=>t('قبله المطعم','Acceptée par le restaurant','Accepted by restaurant'),
    'preparing'=>t('قيد التحضير','En préparation','Preparing'),
    'rejected'=>t('رفضه المطعم','Refusée','Declined'),
    'cancelled'=>t('ملغى','Annulée','Cancelled'),
    'ready'=>switch(o['delivery_state']){
      'test_requested'=>t('جاهز — نبحث عن سائق','Prête — recherche chauffeur','Ready — finding driver'),
      'test_accepted'=>t('السائق في طريقه للمطعم','Chauffeur vers le restaurant','Driver heading to restaurant'),
      'test_arrived'=>t('السائق عند المطعم','Chauffeur au restaurant','Driver at restaurant'),
      'test_in_progress'=>t('الطعام في الطريق','Repas en route','Food on the way'),
      'test_completed'=>t('تم التسليم التجريبي','Livraison test terminée','Test delivery complete'),
      'test_cancelled'=>t('ألغي التوصيل','Livraison annulée','Delivery cancelled'),
      'test_ended_early'=>t('انتهى دون تسليم','Livraison interrompue','Delivery ended early'),
      _=>t('جاهز — تحقق من حالة التوصيل','Prête — vérifiez la livraison','Ready — check delivery status'),
    },
    _=>'—',
  };
}
class FoodOrdersPage extends StatefulWidget{
  const FoodOrdersPage({super.key,required this.language,required this.role,this.onReorder});
  final int language;
  final String role;
  final Future<void> Function(BuildContext,Map<String,dynamic>,int)? onReorder;
  @override State<FoodOrdersPage> createState()=>_FoodOrdersPageState();
}
class _FoodOrdersPageState extends State<FoodOrdersPage> with WidgetsBindingObserver{
  bool _loading=false,_mutating=false,_allowed=false,_failed=false,_loaded=false;
  List<Map<String,dynamic>> _orders=[];
  Set<String> _seenSubmitted={};
  Timer? _timer;
  String? _message;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);_load();_start();
  }
  void _start(){
    _timer?.cancel();
    _timer=Timer.periodic(const Duration(seconds:12),(_){if(mounted&&!_mutating)_load();});
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed){_load();_start();}else{_timer?.cancel();}
  }
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> _load()async{
    if(_loading||_mutating)return;
    setState(()=>_loading=true);
    try{
      final data=foodMap(await Supabase.instance.client.rpc('deligo_food_orders',params:{'p_role':widget.role}).timeout(const Duration(seconds:15)));
      if(!mounted)return;
      final allowed=data['allowed']==true;
      final rows=allowed?foodList(data['orders']):<Map<String,dynamic>>[];
      final submitted=rows.where((o)=>o['status']=='submitted').map((o)=>o['id'].toString()).toSet();
      final newIncoming=allowed&&_loaded&&widget.role=='partner'&&submitted.difference(_seenSubmitted).isNotEmpty;
      setState((){_allowed=allowed;_orders=rows;_seenSubmitted=submitted;_failed=false;_loaded=true;});
      if(newIncoming&&ModalRoute.of(context)?.isCurrent==true)ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content:Text(t('وصل طلب طعام جديد','Nouvelle commande repas','New food order'))));
    }catch(_){if(mounted)setState((){_failed=true;_orders=[];_allowed=false;});}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _advance(Map<String,dynamic> o,String target)async{
    if(_mutating||_loading)return;
    setState(()=>_mutating=true);
    try{
      final result=await Supabase.instance.client.rpc('deligo_food_advance',params:{
        'p_id':o['id'],'p_expected':o['revision'],'p_target':target,
      }).timeout(const Duration(seconds:18));
      if(mounted)setState(()=>_message=foodResult(widget.language,result));
    }catch(_){if(mounted)setState(()=>_message=foodResult(widget.language,null));}
    finally{if(mounted)setState(()=>_mutating=false);}
    if(mounted)await _load();
  }
  Widget _action(Map<String,dynamic> o,String target,String label,{bool confirm=false})=>OutlinedButton(
    onPressed:_loading||_mutating||!_allowed?null:()async{
      if(confirm){
        final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(label),actions:[
          TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('رجوع','Retour','Back'))),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('تأكيد','Confirmer','Confirm'))),
        ]));
        if(!mounted||yes!=true)return;
      }
      await _advance(o,target);
    },child:Text(label));
  Future<void> _rate(Map<String,dynamic> o)async{
    if(_loading||_mutating||widget.role!='rider')return;
    final draft=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_FoodRatingDialog(language:widget.language));
    if(!mounted||draft==null||_mutating)return;
    setState(()=>_mutating=true);
    try{
      final result=await Supabase.instance.client.rpc('deligo_food_rate_order',params:{'p_order':o['id'],'p_stars':draft['stars'],'p_comment':draft['comment']}).timeout(const Duration(seconds:18));
      if(mounted)setState(()=>_message=result=='updated'?t('تم إرسال التقييم للمراجعة.','Note envoyée pour modération.','Rating submitted for review.'):foodResult(widget.language,result));
    }catch(_){if(mounted)setState(()=>_message=foodResult(widget.language,null));}
    finally{if(mounted)setState(()=>_mutating=false);}
    if(mounted)await _load();
  }
  Future<void> _reorder(Map<String,dynamic> o)async{
    final fn=widget.onReorder;
    if(_mutating||_loading||fn==null)return;
    setState(()=>_mutating=true);
    try{await fn(context,o,widget.language);}
    finally{if(mounted){setState(()=>_mutating=false);await _load();}}
  }
  Widget _progress(Map<String,dynamic> o){
    final status=o['status'],delivery=o['delivery_state'];
    if(['rejected','cancelled'].contains(status)||['test_cancelled','test_ended_early'].contains(delivery))
      return Text(foodStatus(widget.language,o),style:TextStyle(color:Theme.of(context).colorScheme.error,fontWeight:FontWeight.w600));
    final step=status=='submitted'?0:status=='accepted'?1:status=='preparing'?2:status=='ready'?
      (delivery=='test_completed'?5:delivery=='test_in_progress'?4:3):0;
    final labels=[t('تم إرسال الطلب','Envoyée','Submitted'),t('قبله المطعم','Acceptée','Accepted'),t('قيد التحضير','Préparation','Preparing'),
      t('جاهز / استلام السائق','Prête / collecte','Ready / pickup'),t('في الطريق','En route','On the way'),t('تم التسليم','Livrée','Delivered')];
    final due=DateTime.tryParse(o['prep_due_at']?.toString()??'')?.toLocal();
    String two(int v)=>v.toString().padLeft(2,'0');
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(var i=0;i<labels.length;i++)Row(children:[
        Icon(i<step||i==5&&step==5?Icons.check_circle:i==step?Icons.radio_button_checked:Icons.radio_button_unchecked,
          size:19,color:i<=step?const Color(0xFF075F54):Theme.of(context).disabledColor),
        const SizedBox(width:8),
        Expanded(child:Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Text(labels[i],
          style:TextStyle(fontWeight:i==step?FontWeight.bold:FontWeight.normal)))),
      ]),
      if(o['prep_minutes']!=null&&step<3)Text(t('التحضير المقدر بعد القبول','Préparation estimée après acceptation','Estimated prep after acceptance')+
        ": ${o['prep_minutes']} "+t('دقيقة','min','min')),
      if(due!=null&&step>=1&&step<3)Text(t('موعد الجاهزية التقديري','Heure prête estimée','Estimated ready time')+
        ": ${two(due.hour)}:${two(due.minute)} "+t('— قابل للتغيير','— indicatif','— estimate only')),
    ]);
  }
  Widget _card(Map<String,dynamic> o){
    final items=foodList(o['items']);
    final status=o['status'];
    final id=o['id'].toString();
    return Card(key:ValueKey(id),child:ExpansionTile(
      initiallyExpanded:status=='submitted'&&widget.role=='partner',
      title:Text(o['store_name'].toString()),
      subtitle:Text('#${id.length>=8?id.substring(0,8):id} · ${foodStatus(widget.language,o)}'),
      trailing:Text("${o['total_dzd']} DZD",style:const TextStyle(fontWeight:FontWeight.w700)),
      childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
      children:[
        if(widget.role=='rider'||o['prep_minutes']!=null)_progress(o),
        for(final item in items)ListTile(dense:true,contentPadding:EdgeInsets.zero,title:Text("${item['qty']} × ${item['name']}"),
          subtitle:foodOrderExtras(item).isEmpty?null:Text(foodOrderExtras(item).map((e)=>"+ ${e['name']} · ${e['price_dzd']} DZD").join(' / ')),
          trailing:Text("${item['unit_total_dzd']??item['price_dzd']} DZD")),
        const Divider(),
        Text(t('الوجبات','Repas','Items')+": ${o['subtotal_dzd']} DZD"),
        Text(t('التوصيل','Livraison','Delivery')+": ${o['delivery_dzd']} DZD"),
        if((o['coupon_discount_dzd'] as num? ??0)>0)Text(t('خصم الكوبون','Remise du code','Coupon discount')+": -${o['coupon_discount_dzd']} DZD"),
        Text(t('المسافة','Distance','Distance')+": ${((o['distance_m'] as num)/1000).toStringAsFixed(1)} km"),
        if(widget.role!='rider')...[
          Text(t('عمولة المطعم المقدرة','Commission restaurant estimée','Estimated restaurant commission')+": ${o['merchant_commission_dzd']} DZD"),
          Text(t('حصة المطعم المقدرة','Part restaurant estimée','Estimated restaurant share')+": ${o['merchant_net_dzd']} DZD"),
        ],
        if(widget.role=='admin')...[
          if(o['merchant_commission_net_dzd']!=null)Text(t('صافي عمولة Deligo بعد الكوبون','Commission Deligo nette après code','Deligo net merchant commission')+": ${o['merchant_commission_net_dzd']} DZD"),
          Text(t('عمولة التوصيل المقدرة','Commission livraison estimée','Estimated delivery commission')+": ${o['delivery_commission_dzd']} DZD"),
          Text(t('حصة السائق المقدرة','Part chauffeur estimée','Estimated driver share')+": ${o['driver_net_dzd']} DZD"),
        ],
        if(widget.role=='partner'&&status=='submitted')...[
          _action(o,'accepted',t('قبول الطلب','Accepter','Accept order')),
          _action(o,'rejected',t('رفض الطلب','Refuser','Decline'),confirm:true),
        ],
        if(widget.role=='partner'&&status=='accepted')_action(o,'preparing',t('بدء التحضير','Préparer','Start preparing')),
        if(widget.role=='partner'&&status=='preparing')_action(o,'ready',t('جاهز — استدعاء السائق','Prête — appeler chauffeur','Ready — request driver'),confirm:true),
        if((widget.role=='rider'&&status=='submitted')||(widget.role=='admin'&&['submitted','accepted','preparing'].contains(status)))
          _action(o,'cancelled',t('إلغاء الطلب','Annuler','Cancel order'),confirm:true),
        if(widget.role=='rider'&&widget.onReorder!=null&&o['partner_id']!=null&&
          (['rejected','cancelled'].contains(status)||['test_completed','test_cancelled','test_ended_early'].contains(o['delivery_state'])))
          OutlinedButton.icon(onPressed:_loading||_mutating?null:()=>_reorder(o),icon:const Icon(Icons.replay),label:Text(t('إعادة الطلب بسعر اليوم','Recommander aux prix actuels','Reorder at current prices'))),
        if(widget.role=='rider'&&o['rating_stars']!=null)Text(t('تقييمك','Votre note','Your rating')+": ★ ${o['rating_stars']}/5"),
        if(widget.role=='rider'&&o['ratings_enabled']==true&&o['delivery_state']=='test_completed'&&o['rating_stars']==null)
          OutlinedButton.icon(onPressed:_loading||_mutating?null:()=>_rate(o),icon:const Icon(Icons.star_outline),label:Text(t('قيّم المطعم','Noter le restaurant','Rate restaurant'))),
        if(widget.role=='rider'&&status=='ready')Text(t('تجد التتبع والاتصال وإلغاء التوصيل في سجل طلبات التطبيق.','Suivi, contact et annulation dans l’historique principal.','Tracking, contact and delivery cancellation are in the main history.')),
      ],
    ));
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
    appBar:AppBar(title:Text(t('طلبات الطعام','Commandes repas','Food orders')),actions:[IconButton(onPressed:_loading||_mutating?null:_load,icon:const Icon(Icons.refresh))]),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      Text(t('طلبات تجريبية — لا دفع أو توصيل حقيقي. تحديث القائمة تلقائي أثناء فتحها.','Commandes test — aucun paiement ni livraison réelle. Actualisation automatique.','Test orders — no actual payment or delivery. Auto-refresh while open.')),
      if(widget.role=='partner'&&_allowed)Text(t('طلبات بانتظار قبولك','Commandes à accepter','Orders awaiting acceptance')+": ${_seenSubmitted.length}",style:Theme.of(context).textTheme.titleMedium),
      if(_loading)const LinearProgressIndicator(),
      if(_message!=null)Padding(padding:const EdgeInsets.all(8),child:Text(_message!)),
      if(_failed)Text(t('تعذر تحميل الطلبات.','Chargement impossible.','Could not load orders.')),
      if(_loaded&&!_failed&&!_allowed)Text(t('الحساب غير مخول.','Compte non autorisé.','Account not authorized.')),
      if(_allowed&&_orders.isEmpty)Padding(padding:const EdgeInsets.all(16),child:Text(t('لا توجد طلبات بعد.','Aucune commande.','No orders yet.'))),
      for(final o in _orders) _card(o),
    ]),
  ));
}

class _FoodRatingDialog extends StatefulWidget{
  const _FoodRatingDialog({required this.language});
  final int language;
  @override State<_FoodRatingDialog> createState()=>_FoodRatingDialogState();
}
class _FoodRatingDialogState extends State<_FoodRatingDialog>{
  int _stars=0;
  final _comment=TextEditingController();
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){_comment.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(t('قيّم المطعم','Noter le restaurant','Rate restaurant')),
    content:SizedBox(width:400,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Wrap(alignment:WrapAlignment.center,children:[
        for(var star=1;star<=5;star++)IconButton(tooltip:"$star/5",onPressed:()=>setState(()=>_stars=star),
          icon:Icon(star<=_stars?Icons.star:Icons.star_border,color:const Color(0xFFE3A341),size:30)),
      ]),
      TextField(controller:_comment,maxLength:200,maxLines:3,decoration:InputDecoration(labelText:t('تعليق اختياري','Commentaire facultatif','Optional comment'))),
      Text(t('التعليق للمراجعة الداخلية فقط. تظهر النجوم بعد الاعتماد.','Commentaire interne uniquement. Note publiée après approbation.','Comment is for internal review only. Stars appear after approval.')),
    ]))),actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),
      FilledButton(onPressed:_stars==0?null:()=>Navigator.pop(context,{'stars':_stars,'comment':_comment.text.trim()}),child:Text(t('إرسال','Envoyer','Submit'))),
    ]);
}
