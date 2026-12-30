import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'food_orders.dart';

Future<dynamic> _opsRpc(String name,[Map<String,dynamic>? params]) =>
    Supabase.instance.client.rpc(name,params:params).timeout(const Duration(seconds:18));
String _clock(int m)=>"${(m~/60).toString().padLeft(2,'0')}:${(m%60).toString().padLeft(2,'0')}";
int? _minute(String text){
  final m=RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
  if(m==null)return null;
  final h=int.parse(m.group(1)!),n=int.parse(m.group(2)!);
  return h<24&&n<60?h*60+n:null;
}
List<String> _days(int l)=> l==0?['الإثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد']:
    l==1?['Lun','Mar','Mer','Jeu','Ven','Sam','Dim']:['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];

class FoodOpsAdminPage extends StatefulWidget {
  const FoodOpsAdminPage({super.key,required this.language});
  final int language;
  @override State<FoodOpsAdminPage> createState()=>_FoodOpsAdminPageState();
}
class _FoodOpsAdminPageState extends State<FoodOpsAdminPage> {
  Map<String,dynamic>? _config;
  final _max=TextEditingController();
  bool _busy=false,_enabled=false;
  String? _message;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  @override void dispose(){_max.dispose();super.dispose();}
  Future<void> _load()async{
    if(_busy)return;setState(()=>_busy=true);
    try{
      final d=foodMap(await _opsRpc('deligo_food_ops_admin_config'));
      if(!mounted)return;
      if(d['allowed']!=true)throw const FormatException('Not allowed');
      final c=foodMap(d['config']);
      setState((){_config=c;_enabled=c['enabled']==true;_max.text=c['max_extra_dzd'].toString();});
    }catch(_){if(mounted)setState((){_config=null;_message=t('تعذر تحميل الإعدادات','Paramètres indisponibles','Settings unavailable');});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _save()async{
    final c=_config;final max=int.tryParse(_max.text.trim());
    if(_busy||c==null)return;
    if(max==null||max<0||max>10000){setState(()=>_message=t('أدخل سقفًا بين 0 و10000 دج','Plafond entre 0 et 10000 DA','Enter a cap from 0 to 10000 DZD'));return;}
    setState(()=>_busy=true);
    try{
      final result=await _opsRpc('deligo_food_ops_admin_save',{'p_expected':c['revision'],'p_enabled':_enabled,'p_max':max});
      if(mounted)setState(()=>_message=foodResult(widget.language,result));
    }catch(_){if(mounted)setState(()=>_message=foodResult(widget.language,null));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,
    child:Scaffold(appBar:AppBar(title:Text(t('إعدادات تشغيل المطاعم','Exploitation restaurants','Restaurant operations')),
      actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_message!=null)Text(_message!),
        if(_config!=null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(t('تفعيل التشغيل المتقدم','Activer exploitation avancée','Enable advanced operations')),
            value:_enabled,onChanged:_busy?null:(v)=>setState(()=>_enabled=v)),
          Text(t('عند الإيقاف تُتجاهل ساعات العمل والإضافات ومدة التحضير في الطلبات الجديدة، ويبقى مفتاح فتح المطعم اليدوي فعالًا. الطلبات السابقة لا تتغيّر.',
            'Désactivé: horaires, suppléments et préparation ignorés pour les nouvelles commandes; ouverture manuelle conservée.',
            'When off, hours, extras and prep estimates are ignored for new orders. Manual opening remains in effect; existing orders are unchanged.')),
          const SizedBox(height:12),
          TextField(controller:_max,enabled:!_busy,maxLength:5,keyboardType:TextInputType.number,
            decoration:InputDecoration(labelText:t('سقف سعر الإضافة الواحدة DZD','Plafond par supplément DZD','Maximum price per extra DZD'))),
          FilledButton(onPressed:_busy?null:_save,child:Text(t('حفظ','Enregistrer','Save'))),
        ]))),
      ])));
}

class FoodOperationsPage extends StatefulWidget{
  const FoodOperationsPage({super.key,required this.language,required this.partnerId});
  final int language;
  final String partnerId;
  @override State<FoodOperationsPage> createState()=>_FoodOperationsPageState();
}
class _FoodOperationsPageState extends State<FoodOperationsPage>{
  Map<String,dynamic>? _data;
  bool _busy=false;
  String? _message;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;setState(()=>_busy=true);
    try{
      final d=foodMap(await _opsRpc('deligo_food_ops_snapshot',{'p_partner':widget.partnerId}));
      if(!mounted)return;
      if(d['allowed']!=true)throw const FormatException('Not allowed');
      setState(()=>_data=d);
    }catch(_){if(mounted)setState((){_data=null;_message=t('تعذر تحميل إعدادات المطعم','Restaurant indisponible','Restaurant settings unavailable');});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutate(String rpc,Map<String,dynamic> params)async{
    if(_busy)return;setState(()=>_busy=true);
    try{
      final r=await _opsRpc(rpc,{'p_partner':widget.partnerId,...params});
      if(mounted)setState(()=>_message=foodResult(widget.language,r));
    }catch(_){if(mounted)setState(()=>_message=foodResult(widget.language,null));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _hours()async{
    final d=_data;if(d==null||_busy)return;
    final value=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_HoursDialog(language:widget.language,data:d));
    if(!mounted||value==null)return;
    await _mutate('deligo_food_ops_save',{'p_expected':d['revision'],...value});
  }
  Future<void> _extra(Map<String,dynamic> item,[Map<String,dynamic>? extra])async{
    final d=_data;if(d==null||_busy)return;
    final value=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_ExtraDialog(language:widget.language,
      extra:extra,max:(d['max_extra_dzd'] as num).toInt()));
    if(!mounted||value==null)return;
    await _mutate('deligo_food_extra_save',{'p_item':item['id'],'p_id':extra?['id'],'p_expected':extra?['revision'],...value});
  }
  @override Widget build(BuildContext context){
    final d=_data;
    return Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,
      child:Scaffold(appBar:AppBar(title:Text(t('أوقات العمل والإضافات','Horaires et suppléments','Hours and extras')),
        actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
        body:ListView(padding:const EdgeInsets.all(16),children:[
          if(_busy)const LinearProgressIndicator(),
          if(_message!=null)Text(_message!),
          if(d!=null)...[
            Text(d['name'].toString(),style:Theme.of(context).textTheme.headlineSmall),
            if(d['enabled']!=true)Text(t('الإعدادات محفوظة للتجربة؛ يجب أن يفعّلها المدير أولًا.','Réglages enregistrés; activation admin requise.','Settings can be saved; admin activation required.')),
            Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(t('الاستقبال اليدوي','Ouverture manuelle','Manual opening')+': '+(d['manual_open']==true?t('مفتوح','Ouvert','Open'):t('مغلق','Fermé','Closed'))),
              Text(t('ساعات العمل','Horaires','Hours')+': '+(d['schedule_enabled']==true?"${_clock((d['open_minute'] as num).toInt())} – ${_clock((d['close_minute'] as num).toInt())}":t('دون جدول','Sans horaires','No schedule'))),
              if(d['schedule_enabled']==true)Text((d['open_days'] as List).whereType<num>().map((v)=>_days(widget.language)[v.toInt()-1]).join(' · ')),
              Text(t('مدة التحضير المقدرة','Préparation estimée','Estimated preparation')+': '+d['prep_minutes'].toString()+' '+t('دقيقة','min','min')),
              OutlinedButton.icon(onPressed:_busy?null:_hours,icon:const Icon(Icons.schedule),label:Text(t('تعديل ساعات العمل والتحضير','Modifier horaires et préparation','Edit hours and prep time'))),
            ]))),
            const SizedBox(height:12),
            Text(t('توفر الوجبات والإضافات','Disponibilité et suppléments','Meal availability and extras'),style:Theme.of(context).textTheme.titleLarge),
            Text(t('عند نفاد جميع الوجبات يُغلق استقبال الطلبات تلقائيًا. أعد فتحه بعد توفير وجبة.',
              'Si tout est épuisé, le restaurant ferme; rouvrez-le après réapprovisionnement.',
              'All meals sold out closes the manual switch; reopen after restocking.')),
            for(final item in foodList(d['menu']))Card(child:ExpansionTile(key:ValueKey(item['id']),title:Text(item['name'].toString()),
              subtitle:Text(item['available']==true?t('متوفرة','Disponible','Available'):t('نفدت','Épuisée','Sold out')),
              childrenPadding:const EdgeInsets.all(12),children:[
                SwitchListTile(title:Text(t('الوجبة متوفرة','Plat disponible','Meal available')),value:item['available']==true,
                  subtitle:item['admin_enabled']==true?null:Text(t('محجوبة من المدير','Bloqué par admin','Blocked by admin')),
                  onChanged:_busy?null:(v)=>_mutate('deligo_food_stock_set',{'p_item':item['id'],'p_expected':item['revision'],'p_available':v})),
                for(final e in foodList(item['extras']))ListTile(title:Text(e['name'].toString()),subtitle:Text("${e['price_dzd']} DZD · "+(e['enabled']==true&&(e['price_dzd'] as num)<=(d['max_extra_dzd'] as num)?t('متاحة','Disponible','Available'):t('مخفية أو فوق السقف','Masqué ou plafond dépassé','Hidden or above price cap'))),
                  trailing:IconButton(onPressed:_busy?null:()=>_extra(item,e),icon:const Icon(Icons.edit_outlined))),
                if(foodList(item['extras']).length<8)OutlinedButton.icon(onPressed:_busy?null:()=>_extra(item),
                  icon:const Icon(Icons.add),label:Text(t('إضافة خيار','Ajouter un supplément','Add extra'))),
              ])),
          ],
        ])));
  }
}

class _HoursDialog extends StatefulWidget{
  const _HoursDialog({required this.language,required this.data});
  final int language;final Map<String,dynamic> data;
  @override State<_HoursDialog> createState()=>_HoursDialogState();
}
class _HoursDialogState extends State<_HoursDialog>{
  late bool _schedule=widget.data['schedule_enabled']==true;
  late final _selected=(widget.data['open_days'] as List).whereType<num>().map((n)=>n.toInt()).toSet();
  late final _open=TextEditingController(text:_clock((widget.data['open_minute'] as num).toInt()));
  late final _close=TextEditingController(text:_clock((widget.data['close_minute'] as num).toInt()));
  late final _prep=TextEditingController(text:widget.data['prep_minutes'].toString());
  String? _error;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){_open.dispose();_close.dispose();_prep.dispose();super.dispose();}
  void _save(){
    final a=_minute(_open.text),b=_minute(_close.text),p=int.tryParse(_prep.text.trim());
    if(a==null||b==null||a==b||p==null||p<5||p>180||_selected.isEmpty){setState(()=>_error=t('اختر أيامًا وساعات مختلفة بصيغة 24 ساعة ومدة 5–180 دقيقة.','Jours, heures distinctes et durée 5–180 min requis.','Select days, distinct 24h times and 5–180 minutes.'));return;}
    Navigator.pop(context,{'p_schedule':_schedule,'p_days':(_selected.toList()..sort()),'p_open':a,'p_close':b,'p_prep':p});
  }
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(t('جدول المطعم','Horaires restaurant','Restaurant schedule')),
    content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      SwitchListTile(title:Text(t('تفعيل الجدول الأسبوعي','Activer les horaires','Use weekly schedule')),value:_schedule,onChanged:(v)=>setState(()=>_schedule=v)),
      Wrap(spacing:6,children:[for(var i=1;i<=7;i++)FilterChip(label:Text(_days(widget.language)[i-1]),selected:_selected.contains(i),
        onSelected:(v)=>setState((){if(v){_selected.add(i);}else{_selected.remove(i);}}))]),
      TextField(controller:_open,maxLength:5,decoration:InputDecoration(labelText:t('وقت الفتح (HH:mm)','Ouverture (HH:mm)','Opens (HH:mm)'))),
      TextField(controller:_close,maxLength:5,decoration:InputDecoration(labelText:t('وقت الإغلاق (HH:mm)','Fermeture (HH:mm)','Closes (HH:mm)'))),
      Text(t('توقيت الجزائر. إذا كان الإغلاق قبل الفتح يمتد العمل لليوم التالي. الجدول نفسه للأيام المحددة.',
        'Heure algérienne. Fermeture avant ouverture = lendemain. Même plage pour les jours choisis.',
        'Algeria time. Earlier closing time means next day. One time window for selected days.')),
      TextField(controller:_prep,maxLength:3,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:t('مدة التحضير بالدقائق','Préparation en minutes','Prep minutes'))),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),
      FilledButton(onPressed:_save,child:Text(t('حفظ','Enregistrer','Save'))),
    ]);
}

class _ExtraDialog extends StatefulWidget{
  const _ExtraDialog({required this.language,required this.extra,required this.max});
  final int language,max;final Map<String,dynamic>? extra;
  @override State<_ExtraDialog> createState()=>_ExtraDialogState();
}
class _ExtraDialogState extends State<_ExtraDialog>{
  late final _name=TextEditingController(text:widget.extra?['name']?.toString()??'');
  late final _price=TextEditingController(text:widget.extra?['price_dzd']?.toString()??'0');
  late bool _enabled=widget.extra?['enabled']==true||widget.extra==null;
  String? _error;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){_name.dispose();_price.dispose();super.dispose();}
  void _save(){
    final n=_name.text.trim(),p=int.tryParse(_price.text.trim());
    if(n.length<2||n.length>60||p==null||p<0||p>10000||(_enabled&&p>widget.max)){
      setState(()=>_error=t('تحقق من الاسم وسقف السعر','Vérifiez nom et plafond','Check name and price cap'));return;
    }
    Navigator.pop(context,{'p_name':n,'p_price':p,'p_enabled':_enabled});
  }
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(t('خيار الوجبة','Supplément','Meal extra')),
    content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:_name,maxLength:60,decoration:InputDecoration(labelText:t('الاسم','Nom','Name'))),
      TextField(controller:_price,maxLength:5,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:t('السعر DZD','Prix DZD','Price DZD'))),
      Text(t('سقف المدير','Plafond admin','Admin cap')+": ${widget.max} DZD"),
      SwitchListTile(title:Text(t('متاحة','Disponible','Available')),value:_enabled,onChanged:(v)=>setState(()=>_enabled=v)),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),
      FilledButton(onPressed:_save,child:Text(t('حفظ','Enregistrer','Save'))),
    ]);
}
