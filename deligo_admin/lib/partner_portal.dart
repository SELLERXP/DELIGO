import 'package:flutter/material.dart';
import 'partner_workspace.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'release_account.dart';
import 'release_common.dart';
import 'parcel_weight.dart';
import 'food_orders.dart';
import 'food_tools.dart';
import 'partner_food_alert.dart';
import 'food_coupons_admin.dart';
import 'food_operations.dart';

String _t(int l,String ar,String fr,String en)=>l==1?fr:l==2?en:ar;
Map<String,dynamic> _map(Object? value){
  if(value is! Map)throw const FormatException('Invalid partner response');
  return Map<String,dynamic>.from(value);
}
List<Map<String,dynamic>> _rows(Object? value){
  if(value is! List)throw const FormatException('Invalid partner list');
  return value.map(_map).toList(growable:false);
}
String _str(Map<String,dynamic> row,String k)=>row[k]?.toString()??'';
int _int(Map<String,dynamic> row,String k){
  final v=row[k];if(v is! num||!v.isFinite||v%1!=0)throw const FormatException('Invalid numeric field');
  return v.toInt();
}
String _status(int l,Object? v)=>switch(v){
  'pending'=>_t(l,'قيد الاعتماد','En attente','Pending approval'),
  'approved'=>_t(l,'معتمد','Approuvé','Approved'),
  'rejected'=>_t(l,'مرفوض','Refusé','Rejected'),
  'suspended'=>_t(l,'موقوف','Suspendu','Suspended'),
  _=>'—',
};
String _result(int l,String result)=>switch(result){
 'updated'=>_t(l,'تم الحفظ','Enregistré','Saved'),
 'no_change'=>_t(l,'لا توجد تغييرات','Aucun changement','No changes'),
 'version_changed'=>_t(l,'تغيّرت البيانات. راجع النسخة الحالية.','Données modifiées. Vérifiez la version actuelle.','Data changed. Review the current version.'),
 'invalid_values'=>_t(l,'راجع القيم المدخلة والحدود المسموح بها.','Vérifiez les valeurs et limites.','Check the values and permitted bounds.'),
 'menu_required'=>_t(l,'أضف وجبة متاحة قبل فتح المطعم.','Ajoutez un plat disponible.','Add an available menu item first.'),
 'limit_reached'=>_t(l,'بلغت الحد التجريبي للعناصر.','Limite de test atteinte.','Test item limit reached.'),
 _=>_t(l,'تعذر إتمام العملية. تحقق من الصلاحية والاتصال.','Opération non confirmée. Vérifiez votre accès et la connexion.','Operation not confirmed. Check access and connection.'),
};
Future<dynamic> _rpc(String name,[Map<String,dynamic>? params])=>
    Supabase.instance.client.rpc(name,params:params).timeout(const Duration(seconds:18));
class _Field {
  const _Field(this.label,this.value,{this.number=false,this.decimal=false,this.max=200});
  final String label,value;final bool number,decimal;final int max;
}
class _Editor extends StatefulWidget {
  const _Editor({required this.language,required this.title,required this.fields});
  final int language;final String title;final List<_Field> fields;
  @override State<_Editor> createState()=>_EditorState();
}
class _EditorState extends State<_Editor>{
  late final List<TextEditingController> _controllers=widget.fields.map((f)=>TextEditingController(text:f.value)).toList();
  @override void dispose(){for(final c in _controllers)c.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.title),
    content:SizedBox(width:470,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(var i=0;i<widget.fields.length;i++)Padding(
        padding:const EdgeInsets.only(bottom:10),child:TextField(controller:_controllers[i],
          maxLength:widget.fields[i].max,keyboardType:widget.fields[i].number?
              TextInputType.numberWithOptions(decimal:widget.fields[i].decimal,signed:widget.fields[i].decimal):TextInputType.text,
          textDirection:widget.fields[i].number?TextDirection.ltr:null,
          decoration:InputDecoration(labelText:widget.fields[i].label,counterText:''),
        )),
    ]))),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:Text(_t(widget.language,'إلغاء','Annuler','Cancel'))),
      FilledButton(onPressed:()=>Navigator.pop(context,_controllers.map((c)=>c.text.trim()).toList()),child:Text(_t(widget.language,'حفظ','Enregistrer','Save'))),
    ],
  );
}
Future<List<String>?> _edit(BuildContext context,int l,String title,List<_Field> fields)=>
    showDialog<List<String>>(context:context,builder:(_)=>_Editor(language:l,title:title,fields:fields));

/// The RPC is authoritative; a client cannot grant itself administrator privileges.
class PartnerPortalGate extends StatefulWidget {
  const PartnerPortalGate({super.key,required this.language,required this.onLanguage,required this.adminBuilder});
  final int language;final ValueChanged<int> onLanguage;final Widget Function() adminBuilder;
  @override State<PartnerPortalGate> createState()=>_PartnerPortalGateState();
}
class _PartnerPortalGateState extends State<PartnerPortalGate> {
  late Future<dynamic> _role=_rpc('deligo_partner_portal_role');
  @override Widget build(BuildContext context)=>FutureBuilder<dynamic>(future:_role,builder:(context,snapshot){
    if(snapshot.connectionState!=ConnectionState.done)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(snapshot.hasError)return Scaffold(appBar:AppBar(title:const Text('Deligo')),body:Center(child:Padding(
      padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(_t(widget.language,'تعذر التحقق من دور الحساب.','Rôle du compte indisponible.','Account role could not be verified.')),
        const SizedBox(height:12),
        FilledButton(onPressed:()=>setState(()=>_role=_rpc('deligo_partner_portal_role')),child:Text(_t(widget.language,'إعادة المحاولة','Réessayer','Retry'))),
        TextButton(onPressed:()=>Supabase.instance.client.auth.signOut(),child:Text(_t(widget.language,'خروج','Déconnexion','Sign out'))),
      ]))));
    if(snapshot.data=='admin')return widget.adminBuilder();
    if(snapshot.data=='partner')return DeligoPartnerWorkspace(language:widget.language,onLanguage:widget.onLanguage);
    return Scaffold(appBar:AppBar(title:const Text('Deligo')),body:Center(child:Padding(
      padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(_t(widget.language,'استخدم حساب مطعم منفصل مؤكد البريد الإلكتروني أو حساب المدير المعتمد.','Utilisez un compte restaurant distinct avec e-mail confirmé ou un compte administrateur approuvé.','Use a separate confirmed restaurant account or approved admin account.')),
        TextButton(onPressed:()=>Supabase.instance.client.auth.signOut(),child:Text(_t(widget.language,'خروج','Déconnexion','Sign out'))),
      ]))));
  });
}

class PartnerHome extends StatefulWidget {
  const PartnerHome({super.key,required this.language,required this.onLanguage});
  final int language;final ValueChanged<int> onLanguage;
  @override State<PartnerHome> createState()=>_PartnerHomeState();
}
class _PartnerHomeState extends State<PartnerHome> {
  Map<String,dynamic>? _partner; List<Map<String,dynamic>> _items=[];
  bool _busy=false,_failed=false,_loaded=false,_allowed=false;String? _message;
  String t(String ar,String fr,String en)=>_t(widget.language,ar,fr,en);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{final data=_map(await _rpc('deligo_partner_snapshot'));
      if(mounted)setState((){
        _allowed=data['allowed']==true;_partner=_allowed&&data['partner']!=null?_map(data['partner']):null;
        _items=_allowed?_rows(data['items']):[];_loaded=true;_failed=false;
      });
    }catch(_){if(mounted)setState((){_failed=true;_loaded=false;_allowed=false;_partner=null;_items=[];});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutate(String name,Map<String,dynamic> params) async {
    if(_busy)return;
    setState(()=>_busy=true);
    try{final result=await _rpc(name,params);if(mounted)setState(()=>_message=_result(widget.language,result.toString()));}
    catch(_){if(mounted)setState(()=>_message=_result(widget.language,'unknown'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _apply()async{
    final p=_partner??{};
    final v=await _edit(context,widget.language,t('بيانات المطعم','Informations restaurant','Restaurant details'),[
      _Field(t('اسم المطعم','Nom','Name'),_str(p,'name'),max:80),
      _Field(t('عنوان المطعم التجريبي','Adresse test','Test address'),_str(p,'address_label'),max:200),
      _Field(t('خط العرض (18 إلى 38)','Latitude (18 à 38)','Latitude (18 to 38)'),_str(p,'latitude'),number:true,decimal:true,max:18),
      _Field(t('خط الطول (-9 إلى 13)','Longitude (-9 à 13)','Longitude (-9 to 13)'),_str(p,'longitude'),number:true,decimal:true,max:18),
    ]);
    if(v==null||!mounted)return;
    final lat=double.tryParse(v[2].replaceAll(',','.')),lon=double.tryParse(v[3].replaceAll(',','.'));
    if(lat==null||lon==null||!lat.isFinite||!lon.isFinite){setState(()=>_message=_result(widget.language,'invalid_values'));return;}
    await _mutate('deligo_partner_apply',{'p_expected':p['revision'],'p_name':v[0],'p_address':v[1],'p_lat':lat,'p_lon':lon});
  }
  Future<void> _editItem([Map<String,dynamic>? item])async{
    final i=item??{};
    final v=await _edit(context,widget.language,t('وجبة','Plat','Menu item'),[
      _Field(t('الاسم','Nom','Name'),_str(i,'name'),max:80),
      _Field(t('الوصف','Description','Description'),_str(i,'description'),max:300),
      _Field(t('السعر بالدينار','Prix DZD','Price DZD'),_str(i,'price_dzd'),number:true,max:6),
    ]);
    if(v==null||!mounted)return;
    final price=int.tryParse(v[2]);
    if(price==null){setState(()=>_message=_result(widget.language,'invalid_values'));return;}
    await _mutate('deligo_partner_save_item',{'p_id':i['id'],'p_expected':i['revision'],'p_name':v[0],
      'p_description':v[1],'p_price':price,'p_available':i['available']??true});
  }
  Future<void> _availability(Map<String,dynamic> i,bool value)=>_mutate('deligo_food_stock_set',{
    'p_partner':_partner?['id'],'p_item':i['id'],'p_expected':i['revision'],'p_available':value});
  @override Widget build(BuildContext context){
    final p=_partner,approved=_partner?['status']=='approved';
    final canEdit=p!=null&&(p['status']=='pending'||p['status']=='approved')&&!_busy;
    return Scaffold(appBar:AppBar(title:const Text('Deligo Partner'),actions:[
      DeligoAccountButton(language:widget.language),
      PopupMenuButton<int>(icon:const Icon(Icons.language),initialValue:widget.language,onSelected:widget.onLanguage,
        itemBuilder:(_)=>const [PopupMenuItem(value:0,child:Text('العربية')),PopupMenuItem(value:1,child:Text('Français')),PopupMenuItem(value:2,child:Text('English'))]),
      IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh)),
      IconButton(onPressed:_busy?null:()=>Supabase.instance.client.auth.signOut(),icon:const Icon(Icons.logout)),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:780),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_message!=null)Padding(padding:const EdgeInsets.only(top:10,bottom:10),child:Text(_message!)),
        if(_failed)Text(t('تعذر تحميل لوحة المطعم.','Chargement impossible.','Could not load the restaurant portal.')),
        if(_loaded&&!_allowed)Text(t('الحساب غير مخول.','Compte non autorisé.','Account not authorized.')),
        if(_loaded&&_allowed)...[
          ReleaseAnnouncement(language:widget.language),
          Text(t('إدارة المطعم','Gestion du restaurant','Restaurant management'),style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:8),Text(t('إدارة قائمة الطعام واستقبال الطلبات التجريبية دون دفع حقيقي.',
            'Menu et commandes test, sans paiement réel.',
            'Menu and test orders, no real payment.')),
          const SizedBox(height:12),
          if(p==null)FilledButton.icon(onPressed:_busy?null:_apply,icon:const Icon(Icons.storefront),label:Text(t('تسجيل مطعم','Inscrire un restaurant','Register restaurant')))
          else...[
            Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(_str(p,'name'),style:Theme.of(context).textTheme.titleLarge),
              Text(_status(widget.language,p['status'])),Text(_str(p,'address_label')),
              if(p['status']=='pending'||p['status']=='rejected')OutlinedButton(onPressed:_busy?null:_apply,child:Text(t('تعديل وإرسال طلب الاعتماد','Modifier et soumettre','Edit and submit application'))),
              if(approved)SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(t('المطعم مفتوح للطلبات','Restaurant ouvert aux commandes','Store open for orders')),
                value:p['accepting_orders']==true,onChanged:_busy?null:(v)=>_mutate('deligo_partner_set_open',{'p_expected':p['revision'],'p_open':v})),
              if(p['status']=='suspended')Text(t('المطعم موقوف بقرار الإدارة.','Restaurant suspendu.','Restaurant suspended by administration.')),
            ]))),
            OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodCatalogToolsPage(language:widget.language,partnerId:p['id'].toString(),admin:false))),
              icon:const Icon(Icons.photo_library_outlined),label:Text(t('صور وتصنيفات وعروض','Photos, catégories et offres','Photos, categories and offers'))),
            if(canEdit)OutlinedButton.icon(onPressed:()async{
              await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOperationsPage(language:widget.language,partnerId:p['id'].toString())));
              if(mounted)await _load();
            },icon:const Icon(Icons.schedule),label:Text(t('أوقات العمل والتحضير والإضافات','Horaires, préparation et suppléments','Hours, preparation and extras'))),
            if(approved)PartnerFoodAlert(language:widget.language),
            const SizedBox(height:14),
            Row(children:[Expanded(child:Text(t('قائمة الطعام','Menu','Menu'),style:Theme.of(context).textTheme.titleLarge)),
              FilledButton.icon(onPressed:canEdit?()=>_editItem():null,icon:const Icon(Icons.add),label:Text(t('وجبة','Plat','Item')))]),
            if(_items.isEmpty)Padding(padding:const EdgeInsets.all(16),child:Text(t('لا توجد وجبات بعد.','Aucun plat.','No menu items yet.'))),
            for(final i in _items)Card(child:ListTile(
              title:Text(_str(i,'name')),
              subtitle:Text('${_str(i,'price_dzd')} DZD · ${i['admin_enabled']==true?t('مسموح','Autorisé','Allowed'):t('محجوب من المدير','Bloqué','Blocked by admin')}\n${_str(i,'description')}'),
              leading:IconButton(icon:const Icon(Icons.edit_outlined),onPressed:canEdit?()=>_editItem(i):null),
              trailing:Tooltip(message:i['available']==true?t('متوفرة — اضغط عند نفادها','Disponible — désactiver si épuisée','Available — disable when sold out'):t('نفدت — اضغط لإتاحتها','Épuisée — réactiver','Sold out — enable when restocked'),
                child:Switch(value:i['available']==true,onChanged:canEdit?(v)=>_availability(i,v):null)),
            )),
          ],
        ],
      ]),
    ))));
  }
}

class PartnerAdminPanel extends StatefulWidget {
  const PartnerAdminPanel({super.key,required this.language});
  final int language;
  @override State<PartnerAdminPanel> createState()=>_PartnerAdminPanelState();
}
class _PartnerAdminPanelState extends State<PartnerAdminPanel> {
  Map<String,dynamic>? _food,_limits;
  List<Map<String,dynamic>> _partners=[];
  Map<String,dynamic>? _store;List<Map<String,dynamic>> _menu=[];
  bool _busy=false,_failed=false;String? _message;
  String t(String ar,String fr,String en)=>_t(widget.language,ar,fr,en);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;setState(()=>_busy=true);
    try{
      final data=_map(await _rpc('deligo_admin_partner_overview'));
      if(data['approved']!=true)throw const FormatException('Not approved');
      final stores=_rows(data['partners']);
      Map<String,dynamic>? selected;
      for(final p in stores){if(p['id']==_store?['id'])selected=p;}
      List<Map<String,dynamic>> menu=[];
      if(selected!=null){
        final response=_map(await _rpc('deligo_admin_partner_items',{'p_id':selected['id']}));
        if(response['approved']!=true)throw const FormatException('Not approved');
        menu=_rows(response['items']);
      }
      final food=_map(data['food']),limits=_map(data['parcel_limits']);
      if(mounted)setState((){_food=food;_limits=limits;_partners=stores;_store=selected;_menu=menu;_failed=false;});
    }catch(_){if(mounted)setState((){_failed=true;_food=null;_limits=null;_partners=[];_store=null;_menu=[];});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutate(String name,Map<String,dynamic> params)async{
    if(_busy)return;setState(()=>_busy=true);
    try{final response=await _rpc(name,params);if(mounted)setState(()=>_message=_result(widget.language,response.toString()));}
    catch(_){if(mounted)setState(()=>_message=_result(widget.language,'unknown'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _select(Map<String,dynamic> p)async{
    if(_busy)return;setState((){_store=p;_menu=[];});await _load();
  }
  Future<void> _editLimits()async{
    final p=_limits;if(p==null)return;
    String kg(String k)=>formatParcelWeight(_int(p,k)).replaceFirst(' kg','');
    final v=await _edit(context,widget.language,t('حدود وزن الطرود','Limites de poids','Parcel weight limits'),[
      _Field(t('الحد الأدنى kg','Minimum kg','Minimum kg'),kg('min_g'),number:true,decimal:true,max:8),
      _Field(t('الحد الأقصى kg','Maximum kg','Maximum kg'),kg('max_g'),number:true,decimal:true,max:8),
    ]);
    if(v==null||!mounted)return;
    final min=parseParcelWeight(v[0]),max=parseParcelWeight(v[1]);
    if(min==null||max==null||min>max){setState(()=>_message=_result(widget.language,'invalid_values'));return;}
    await _mutate('deligo_admin_set_parcel_limits',{'p_expected_version':p['version'],'p_min_g':min,'p_max_g':max});
  }
  Future<void> _saveFood(Map<String,dynamic> f,bool enabled,{List<int>? values,bool? ordering})=>_mutate('deligo_admin_set_food_order_config',{
    'p_expected':f['id'],'p_catalog':enabled,
    'p_base':values?[0]??f['base_dzd'],'p_km':values?[1]??f['per_km_dzd'],
    'p_minimum':values?[2]??f['minimum_dzd'],'p_delivery_commission':values?[3]??f['delivery_commission_pct'],
    'p_merchant_commission':values?[4]??f['merchant_commission_pct'],
    'p_ordering':enabled&&(ordering??(f['ordering_enabled']==true)),
    'p_radius':values?[5]??f['max_delivery_km'],
  });
  Future<void> _editFood()async{
    final f=_food;if(f==null)return;
    final v=await _edit(context,widget.language,t('تعريفة توصيل الطعام','Tarif livraison repas','Food delivery tariff'),[
      _Field(t('الانطلاق DZD','Base DZD','Base DZD'),_str(f,'base_dzd'),number:true,max:4),
      _Field(t('لكل كم DZD','Par km DZD','Per km DZD'),_str(f,'per_km_dzd'),number:true,max:4),
      _Field(t('الحد الأدنى DZD','Minimum DZD','Minimum DZD'),_str(f,'minimum_dzd'),number:true,max:4),
      _Field(t('عمولة التوصيل %','Commission livraison %','Delivery commission %'),_str(f,'delivery_commission_pct'),number:true,max:2),
      _Field(t('عمولة المطعم %','Commission restaurant %','Merchant commission %'),_str(f,'merchant_commission_pct'),number:true,max:2),
      _Field(t('أقصى مسافة توصيل كم','Distance maximale km','Maximum delivery km'),_str(f,'max_delivery_km'),number:true,max:3),
    ]);
    if(v==null||!mounted)return;
    final nums=v.map(int.tryParse).toList();if(nums.any((n)=>n==null)){setState(()=>_message=_result(widget.language,'invalid_values'));return;}
    await _saveFood(f,f['catalog_enabled']==true,values:nums.cast<int>());
  }
  Future<void> _review(Map<String,dynamic> p,String state)async{
    final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(t('تأكيد قرار المطعم','Confirmer le statut','Confirm restaurant status')),
      content:Text('${_str(p,'name')} — ${_status(widget.language,state)}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(t('إلغاء','Annuler','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(t('تأكيد','Confirmer','Confirm')))],
    ));
    if(yes==true&&mounted)await _mutate('deligo_admin_review_partner',{'p_id':p['id'],'p_expected':p['revision'],'p_status':state});
  }
  Widget _panel(List<Widget> children)=>Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children)));
  @override Widget build(BuildContext context){
    final f=_food,p=_limits,selected=_store;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(t('المطاعم وإعدادات الخدمات','Restaurants et services','Restaurants & services'),style:Theme.of(context).textTheme.headlineSmall)),
        IconButton(icon:const Icon(Icons.refresh),onPressed:_busy?null:_load)]),
      if(_busy)const LinearProgressIndicator(),
      if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(_message!)),
      if(_failed)Text(t('تعذر تحميل إعدادات المطاعم. تحقق من تحديث SQL 0023.','Vérifiez la migration SQL 0023.','Could not load settings. Check SQL migration 0023.')),
      if(p!=null)_panel([
        Text(t('نطاق وزن الطرود','Poids des colis','Parcel weight limits'),style:Theme.of(context).textTheme.titleLarge),
        Text('${formatParcelWeight(_int(p,'min_g'))} – ${formatParcelWeight(_int(p,'max_g'))}'),
        Text(t('السعر لكل كغ في صفحة تسعير الطرود. يطبق التعديل على الطلبات الجديدة فقط.',
          'Prix/kg dans les tarifs colis. Les modifications concernent les nouvelles demandes.',
          'Price/kg is in parcel pricing. Changes apply to new requests only.')),
        OutlinedButton(onPressed:_busy?null:_editLimits,child:Text(t('تعديل الحدود','Modifier les limites','Edit limits'))),
      ]),
      if(f!=null)_panel([
        Text(t('توصيل الطعام — إعداد تجريبي','Livraison repas — configuration test','Food delivery — test configuration'),style:Theme.of(context).textTheme.titleLarge),
        Text('${_str(f,'base_dzd')} DZD + ${_str(f,'per_km_dzd')} DZD/km · Min ${_str(f,'minimum_dzd')} DZD'),
        Text(t('عمولة التوصيل','Commission livraison','Delivery commission')+': ${_str(f,'delivery_commission_pct')}% · '+t('عمولة المطعم','Commission restaurant','Merchant commission')+': ${_str(f,'merchant_commission_pct')}%'),
        OutlinedButton(onPressed:_busy?null:_editFood,child:Text(t('تعديل التعريفة','Modifier le tarif','Edit tariff'))),
        SwitchListTile(title:Text(t('إتاحة الكتالوج','Catalogue disponible','Catalog available')),subtitle:Text(t('عرض القوائم للزبائن','Afficher les menus','Show menus to customers')),
          value:f['catalog_enabled']==true,onChanged:_busy?null:(v)=>_saveFood(f,v)),
        Text(t('أقصى مسافة توصيل','Distance maximale','Maximum delivery distance')+": ${f['max_delivery_km']} km"),
        SwitchListTile(title:Text(t('تفعيل طلبات الطعام التجريبية','Activer commandes repas test','Enable test food orders')),
          subtitle:Text(t('لا يوجد دفع أو توصيل حقيقي.','Aucun paiement ni livraison réelle.','No real payment or delivery.')),
          value:f['ordering_enabled']==true,onChanged:_busy||f['catalog_enabled']!=true?null:(v)=>_saveFood(f,true,ordering:v)),
        OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOrdersPage(language:widget.language,role:'admin'))),
          icon:const Icon(Icons.receipt_long_outlined),label:Text(t('مراقبة طلبات الطعام','Suivi commandes repas','Monitor food orders'))),
      ]),
      OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodFeaturesAdminPage(language:widget.language))),
        icon:const Icon(Icons.tune),label:Text(t('إدارة الصور والتصنيفات والعروض والتقييمات','Photos, catégories, promotions et notes','Photos, categories, offers and ratings'))),
      OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodCouponsAdminPage(language:widget.language))),
        icon:const Icon(Icons.confirmation_number_outlined),label:Text(t('إدارة أكواد التخفيض','Codes promotionnels','Coupon management'))),
      OutlinedButton.icon(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOpsAdminPage(language:widget.language))),
        icon:const Icon(Icons.schedule),label:Text(t('إعدادات تشغيل المطاعم','Exploitation restaurants','Restaurant operation settings'))),
      const SizedBox(height:10),Text(t('المطاعم المسجلة','Restaurants inscrits','Registered restaurants'),style:Theme.of(context).textTheme.titleLarge),
      if(f!=null&&_partners.isEmpty)Text(t('لا توجد مطاعم بعد.','Aucun restaurant inscrit.','No restaurants yet.')),
      for(final p in _partners)_panel([
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.storefront_outlined),title:Text(_str(p,'name')),
          subtitle:Text('${_status(widget.language,p['status'])} · ${_str(p,'item_count')}\n${_str(p,'email')}\n${_str(p,'address_label')}')),
        Wrap(spacing:8,runSpacing:8,children:[
          if(p['status']!='approved')FilledButton(onPressed:_busy?null:()=>_review(p,'approved'),child:Text(t('اعتماد','Approuver','Approve'))),
          if(p['status']!='rejected')OutlinedButton(onPressed:_busy?null:()=>_review(p,'rejected'),child:Text(t('رفض','Refuser','Reject'))),
          if(p['status']!='suspended')OutlinedButton(onPressed:_busy?null:()=>_review(p,'suspended'),child:Text(t('تعطيل','Suspendre','Suspend'))),
          TextButton(onPressed:_busy?null:()=>_select(p),child:Text(t('إدارة القائمة','Gérer le menu','Manage menu'))),
          OutlinedButton(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodCatalogToolsPage(language:widget.language,partnerId:p['id'].toString(),admin:true))),
            child:Text(t('مراجعة الصور والعروض','Photos et offres','Review photos and offers'))),
          OutlinedButton(onPressed:_busy?null:()async{
            await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOperationsPage(language:widget.language,partnerId:p['id'].toString())));
            if(mounted)await _load();
          },child:Text(t('الأوقات والتوفر والإضافات','Horaires et disponibilité','Hours, availability and extras'))),
        ]),
      ]),
      if(selected!=null)_panel([
        Text('${t('قائمة','Menu','Menu')}: ${_str(selected,'name')}',style:Theme.of(context).textTheme.titleLarge),
        if(_menu.isEmpty)Text(t('لا توجد وجبات','Aucun plat','No menu items')),
        for(final i in _menu)SwitchListTile(title:Text(_str(i,'name')),subtitle:Text('${_str(i,'price_dzd')} DZD'),
          value:i['admin_enabled']==true,onChanged:_busy?null:(v)=>_mutate('deligo_admin_set_food_item',{'p_partner':selected['id'],'p_item':i['id'],'p_expected':i['revision'],'p_enabled':v})),
      ]),
    ]);
  }
}
