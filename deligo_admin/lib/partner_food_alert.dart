import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'food_orders.dart';

/// This is a foreground web/app alert, not browser background push.
class PartnerFoodAlert extends StatefulWidget{
  const PartnerFoodAlert({super.key,required this.language});
  final int language;
  @override State<PartnerFoodAlert> createState()=>_PartnerFoodAlertState();
}
class _PartnerFoodAlertState extends State<PartnerFoodAlert> with WidgetsBindingObserver{
  Timer? _timer;
  Set<String> _seen={};
  int _count=0;
  bool _busy=false,_loaded=false,_failed=false,_sound=false;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted){_load();_start();}});
  }
  void _start(){
    _timer?.cancel();
    _timer=Timer.periodic(const Duration(seconds:10),(_){
      if(mounted&&ModalRoute.of(context)?.isCurrent==true)_load();
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed){if(mounted&&ModalRoute.of(context)?.isCurrent==true)_load();_start();}
    else{_timer?.cancel();}
  }
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> _play()async{try{await SystemSound.play(SystemSoundType.alert);}catch(_){}}
  Future<void> _load()async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final d=foodMap(await Supabase.instance.client.rpc('deligo_partner_food_alert').timeout(const Duration(seconds:12)));
      if(d['allowed']!=true||d['ids'] is! List||d['count'] is! num)throw const FormatException('Alert unavailable');
      final ids=(d['ids'] as List).whereType<String>().toSet();
      if(!mounted)return;
      final isNew=_loaded&&ids.difference(_seen).isNotEmpty;
      setState((){_count=(d['count'] as num).toInt();_seen=ids;_loaded=true;_failed=false;});
      if(isNew&&ModalRoute.of(context)?.isCurrent==true){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text(t('وصل طلب طعام جديد','Nouvelle commande repas','New food order'))));
        if(_sound)unawaited(_play());
      }
    }catch(_){if(mounted)setState(()=>_failed=true);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _orders()async{
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOrdersPage(language:widget.language,role:'partner')));
    if(mounted)_load();
  }
  @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(children:[
      Expanded(child:Text(t('الطلبات بانتظار القبول','Commandes à accepter','Orders awaiting acceptance'),style:Theme.of(context).textTheme.titleMedium)),
      if(_loaded&&!_failed)CircleAvatar(backgroundColor:const Color(0xFF075F54),foregroundColor:Colors.white,child:Text("$_count")),
      IconButton(tooltip:t('تحديث','Actualiser','Refresh'),onPressed:_busy?null:_load,icon:const Icon(Icons.refresh)),
    ]),
    if(_failed)Text(t('تعذر تحديث التنبيهات. افتح الطلبات للتحقق.','Alertes indisponibles. Consultez les commandes.','Alerts unavailable. Check orders.')),
    FilledButton.icon(onPressed:_orders,icon:const Icon(Icons.receipt_long_outlined),label:Text(t('استقبال الطلبات','Commandes reçues','Incoming orders'))),
    SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(t('صوت التنبيه داخل الصفحة','Son dans la page','In-page alert sound')),
      subtitle:Text(t('يعمل أثناء فتح التطبيق أو البوابة فقط؛ لا ينبه في الخلفية.','Application ou portail ouvert uniquement, pas en arrière-plan.','Only while the app or portal is open; no background alert.')),
      value:_sound,onChanged:(v){setState(()=>_sound=v);if(v)unawaited(_play());}),
  ])));
}
