import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'food_orders.dart';

Future<dynamic> _rpc(String name,[Map<String,dynamic>? params])=>Supabase.instance.client.rpc(name,params:params).timeout(const Duration(seconds:18));
class FoodCouponsAdminPage extends StatefulWidget{
  const FoodCouponsAdminPage({super.key,required this.language});
  final int language;
  @override State<FoodCouponsAdminPage> createState()=>_FoodCouponsAdminPageState();
}
class _FoodCouponsAdminPageState extends State<FoodCouponsAdminPage>{
  Map<String,dynamic>? _data;
  bool _busy=false,_failed=false;
  String? _notice;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;setState(()=>_busy=true);
    try{
      final d=foodMap(await _rpc('deligo_food_admin_coupons'));
      if(mounted)setState((){_data=d['allowed']==true?d:null;_failed=d['allowed']!=true;});
    }catch(_){if(mounted)setState((){_data=null;_failed=true;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutate(String name,Map<String,dynamic> params)async{
    if(_busy)return;setState(()=>_busy=true);
    try{final result=await _rpc(name,params);if(mounted)setState(()=>_notice=result=='updated'?t('تم الحفظ','Enregistré','Saved'):foodResult(widget.language,result));}
    catch(_){if(mounted)setState(()=>_notice=foodResult(widget.language,null));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _edit([Map<String,dynamic>? row])async{
    final d=_data;if(d==null||_busy)return;
    final draft=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_CouponEditor(language:widget.language,row:row,partners:foodList(d['partners'])));
    if(draft==null||!mounted)return;
    await _mutate('deligo_food_admin_coupon_save',{'p_id':row?['id'],'p_expected':row?['revision'],...draft});
  }
  String _expiry(Object? value){
    final d=DateTime.tryParse(value?.toString()??'')?.toLocal();
    if(d==null)return '—';
    String two(int x)=>x.toString().padLeft(2,'0');
    return "${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}";
  }
  @override Widget build(BuildContext context){
    final d=_data;
    final cfg=d==null?<String,dynamic>{}:foodMap(d['config']);
    final coupons=d==null?<Map<String,dynamic>>[]:foodList(d['coupons']);
    return Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
      appBar:AppBar(title:Text(t('أكواد التخفيض','Codes promotionnels','Coupon management')),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_notice!=null)Text(_notice!),
        if(_failed)Text(t('تعذر تحميل الكوبونات.','Codes indisponibles.','Coupons unavailable.')),
        if(d!=null)...[
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(t('تفعيل الكوبونات التجريبية','Activer les codes test','Enable test coupons')),
              value:cfg['enabled']==true,onChanged:_busy?null:(v)=>_mutate('deligo_food_admin_coupon_config',{'p_expected':cfg['revision'],'p_enabled':v})),
            Text(t('يموّل Deligo الخصم من عمولة المطعم المتاحة فقط، دون تغيير حصة المطعم والسائق. قد يكون الخصم الفعلي أقل من النسبة.','Remise financée par la commission Deligo disponible, sans modifier les parts restaurant/chauffeur.','Discount comes only from available Deligo merchant commission; restaurant and driver shares stay unchanged.')),
            const SizedBox(height:10),
            FilledButton.icon(onPressed:_busy?null:()=>_edit(),icon:const Icon(Icons.add),label:Text(t('إنشاء كود','Créer un code','Create coupon'))),
          ]))),
          for(final c in coupons)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[Expanded(child:Text(c['code'].toString(),style:Theme.of(context).textTheme.titleLarge,textDirection:TextDirection.ltr)),
              IconButton(onPressed:_busy?null:()=>_edit(c),icon:const Icon(Icons.edit_outlined))]),
            Text(c['active']==true?t('مفعّل','Actif','Active'):t('معطّل','Inactif','Disabled')),
            Text("${c['discount_pct']}% · Max ${c['max_discount_dzd']} DZD · Min ${c['min_subtotal_dzd']} DZD"),
            Text(c['partner_name']?.toString()??t('كل المطاعم','Tous les restaurants','All restaurants')),
            Text(t('انتهاء الصلاحية','Expiration','Expires')+": ${_expiry(c['expires_at'])}"),
            Text(t('الاستخدام','Utilisations','Uses')+": ${c['uses']}/${c['max_redemptions']} · "+t('لكل زبون','Par client','Per rider')+": ${c['per_rider_limit']}"),
            Text(t('إجمالي الخصومات التجريبية','Remises test totales','Total test discounts')+": ${c['discount_used_dzd']} DZD"),
          ]))),
          if(coupons.isEmpty)Text(t('لا توجد أكواد بعد.','Aucun code.','No coupons yet.')),
        ],
      ]),
    ));
  }
}
class _CouponEditor extends StatefulWidget{
  const _CouponEditor({required this.language,required this.row,required this.partners});
  final int language;final Map<String,dynamic>? row;final List<Map<String,dynamic>> partners;
  @override State<_CouponEditor> createState()=>_CouponEditorState();
}
class _CouponEditorState extends State<_CouponEditor>{
  late final _code=TextEditingController(text:widget.row?['code']?.toString()??'');
  late final _pct=TextEditingController(text:widget.row?['discount_pct']?.toString()??'10');
  late final _max=TextEditingController(text:widget.row?['max_discount_dzd']?.toString()??'300');
  late final _min=TextEditingController(text:widget.row?['min_subtotal_dzd']?.toString()??'500');
  late final _uses=TextEditingController(text:widget.row?['max_redemptions']?.toString()??'100');
  late final _per=TextEditingController(text:widget.row?['per_rider_limit']?.toString()??'1');
  late final _days=TextEditingController(text:widget.row==null?'30':'');
  late String _partner=widget.row?['partner_id']?.toString()??'';
  late bool _active=widget.row?['active']==true;
  String? _error;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){for(final c in [_code,_pct,_max,_min,_uses,_per,_days])c.dispose();super.dispose();}
  Widget _number(TextEditingController c,String label,{int max=8})=>TextField(controller:c,keyboardType:TextInputType.number,maxLength:max,decoration:InputDecoration(labelText:label,counterText:''));
  bool _bound(int? n,int a,int b)=>n!=null&&n>=a&&n<=b;
  void _save(){
    final code=_code.text.trim().toUpperCase();
    final pct=int.tryParse(_pct.text.trim()),mx=int.tryParse(_max.text.trim()),mn=int.tryParse(_min.text.trim()),uses=int.tryParse(_uses.text.trim()),per=int.tryParse(_per.text.trim()),days=int.tryParse(_days.text.trim());
    if(!RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)||!_bound(pct,1,90)||!_bound(mx,1,100000)||!_bound(mn,1,20000000)||!_bound(uses,1,100000)||!_bound(per,1,20)||per! > uses!||
      (widget.row==null||_days.text.trim().isNotEmpty)&&!_bound(days,1,365)){
      setState(()=>_error=t('راجع القيم: الكود من 3 إلى 24 حرفًا لاتينيًا أو رقمًا، وصلاحية 1–365 يومًا.','Vérifiez code, montants et durée.','Check code, amounts and duration.'));return;
    }
    Navigator.pop(context,{'p_code':code,'p_partner':_partner.isEmpty?null:_partner,'p_pct':pct,'p_max':mx,'p_min':mn,'p_uses':uses,'p_per_rider':per,'p_active':_active,'p_days':days});
  }
  @override Widget build(BuildContext context){
    final partners=widget.partners;
    final found=partners.any((p)=>p['id']==_partner);
    return AlertDialog(title:Text(t('إعداد الكوبون','Paramètres du code','Coupon settings')),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:_code,enabled:widget.row==null,maxLength:24,textCapitalization:TextCapitalization.characters,decoration:InputDecoration(labelText:t('رمز الكوبون','Code promotionnel','Coupon code'))),
        DropdownButtonFormField<String>(isExpanded:true,value:_partner,
          decoration:InputDecoration(labelText:t('المطعم','Restaurant','Restaurant')),
          items:[
            DropdownMenuItem(value:'',child:Text(t('كل المطاعم','Tous','All restaurants'))),
            if(_partner.isNotEmpty&&!found)DropdownMenuItem(value:_partner,child:Text(widget.row?['partner_name']?.toString()??_partner)),
            for(final p in partners)DropdownMenuItem(value:p['id'].toString(),child:Text(p['name'].toString(),overflow:TextOverflow.ellipsis)),
          ],onChanged:(v)=>setState(()=>_partner=v??'')),
        _number(_pct,t('نسبة التخفيض %','Réduction %','Discount %'),max:2),
        _number(_max,t('سقف الخصم DZD','Plafond DZD','Discount cap DZD')),
        _number(_min,t('حد أدنى لسعر الوجبات DZD','Minimum repas DZD','Minimum food subtotal DZD')),
        _number(_uses,t('عدد الاستعمالات الكلي','Utilisations totales','Total uses')),
        _number(_per,t('الحد لكل زبون','Limite par client','Per rider limit'),max:2),
        _number(_days,widget.row==null?t('الصلاحية بالأيام','Durée en jours','Validity days'):t('تمديد بالأيام (فارغ = دون تغيير)','Prolonger (vide = inchangé)','Renew days (blank = unchanged)'),max:3),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(t('مفعّل','Actif','Active')),value:_active,onChanged:(v)=>setState(()=>_active=v)),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]))),actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),
        FilledButton(onPressed:_save,child:Text(t('حفظ','Enregistrer','Save'))),
      ]);
  }
}
