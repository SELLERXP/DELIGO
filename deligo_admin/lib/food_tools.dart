import 'dart:convert';
import 'dart:typed_data';
import 'restaurant_photo_codec.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'food_orders.dart';
import 'food_photo.dart';

Future<dynamic> _rpc(String name,[Map<String,dynamic>? p])=>Supabase.instance.client.rpc(name,params:p).timeout(const Duration(seconds:22));
String _message(int l,Object? code)=>switch(code){
  'updated'=>foodText(l,'تم الحفظ','Enregistré','Saved'),
  'no_change'=>foodText(l,'محفوظ بالفعل','Déjà enregistré','Already saved'),
  'version_changed'=>foodText(l,'تغيّرت البيانات. حدّث الصفحة.','Données modifiées. Actualisez.','Data changed. Refresh.'),
  'invalid_values'=>foodText(l,'راجع القيم والحدود المسموحة.','Vérifiez les valeurs et limites.','Check values and limits.'),
  'invalid_photo'=>foodText(l,'الصورة غير صالحة أو حجمها كبير.','Image invalide ou trop grande.','Invalid image or too large.'),
  'limit_reached'=>foodText(l,'تم بلوغ الحد التجريبي.','Limite de test atteinte.','Test limit reached.'),
  _=>foodText(l,'تعذر تأكيد العملية. تحقق من الاتصال والصلاحية.','Opération non confirmée. Vérifiez la connexion et les droits.','Operation unconfirmed. Check connection and access.'),
};
String _photoState(int l,Object? state)=>switch(state){
  'approved'=>foodText(l,'معتمدة','Approuvée','Approved'),
  'pending'=>foodText(l,'بانتظار الاعتماد','En attente','Pending approval'),
  'rejected'=>foodText(l,'مخفية بقرار الإدارة','Masquée par admin','Hidden by admin'),
  _=>foodText(l,'لا توجد صورة','Aucune photo','No photo'),
};
String _ratingState(int l,Object? state)=>switch(state){
  'approved'=>foodText(l,'منشور','Publié','Published'),
  'hidden'=>foodText(l,'مخفي','Masqué','Hidden'),
  _=>foodText(l,'قيد المراجعة','En attente','Pending review'),
};

Future<Uint8List> _thumbnail(XFile file) async {
  if (await file.length() > 5 * 1024 * 1024) {
    throw const FormatException('input_size');
  }
  return prepareRestaurantPhoto(await file.readAsBytes());
}

/// Shared owner/admin per-store photo and promotion management.
class FoodCatalogToolsPage extends StatefulWidget{
  const FoodCatalogToolsPage({super.key,required this.language,required this.partnerId,required this.admin,this.focusItemId});
  final int language;final String partnerId;final bool admin;final String? focusItemId;
  @override State<FoodCatalogToolsPage> createState()=>_FoodCatalogToolsPageState();
}
class _FoodCatalogToolsPageState extends State<FoodCatalogToolsPage>{
  Map<String,dynamic>? _data;
  bool _busy=false,_failed=false;
  String? _notice;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  bool get _ownerEditable=>!widget.admin&&['pending','approved'].contains(_data?['status']);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final data=foodMap(await _rpc('deligo_food_manage_snapshot',{'p_partner':widget.partnerId}));
      if(mounted)setState((){_data=data['allowed']==true?data:null;_failed=data['allowed']!=true;});
    }catch(_){if(mounted)setState((){_data=null;_failed=true;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutation(String rpc,Map<String,dynamic> params)async{
    if(_busy)return;setState(()=>_busy=true);
    try{final result=await _rpc(rpc,params);if(mounted)setState(()=>_notice=_message(widget.language,result));}
    catch(_){if(mounted)setState(()=>_notice=_message(widget.language,null));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _photo(Map<String,dynamic> row,{required bool store,bool remove=false})async{
    if(_busy||!_ownerEditable)return;
    setState(()=>_busy=true);
    try{
      String? encoded;
      if(!remove){
        final file=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:1024,maxHeight:1024,imageQuality:85,requestFullMetadata:false);
        if(file==null)return;
        final png=await _thumbnail(file);
        encoded=base64Encode(png);
      }
      if(!mounted)return;
      final result=await _rpc('deligo_food_set_photo',{'p_partner':widget.partnerId,'p_item':store?null:row['id'],'p_version':row['photo_version'],'p_png':encoded});
      if(mounted)setState(()=>_notice=_message(widget.language,result));
    }catch(error){
      if(error is PostgrestException){
        debugPrint('Deligo photo RPC: ${error.code}');
        if(mounted)setState(()=>_notice=error.code=='PGRST202'||error.code=='42883'
          ? t('دالة حفظ الصور غير متاحة في قاعدة البيانات.','Fonction de sauvegarde absente.','Photo RPC missing.')
          : error.code=='42501'
            ? t('رفضت قاعدة البيانات صلاحية رفع الصورة.','Droits de photo refusés.','Photo access denied.')
            : t('تعذر حفظ الصورة في قاعدة البيانات.','Échec de sauvegarde côté serveur.','Backend could not save the photo.'));
      }else{
        debugPrint('Deligo photo conversion: ${error.runtimeType}');
        if(mounted)setState(()=>_notice=error is FormatException && error.message=='input_size'
          ? t('حجم الصورة الأصلية أكبر من 5 ميغابايت أو الملف فارغ.','Fichier vide ou supérieur à 5 Mo.','Empty file or larger than 5 MB.')
          : error is FormatException && error.message=='input_dimensions'
            ? t('أبعاد الصورة كبيرة جدًا. اختر صورة بدقة أقل.','Dimensions trop grandes. Réduisez la résolution.','Image dimensions too large. Choose a lower resolution.')
            : t('تعذر تجهيز الصورة. اختر JPG أو PNG صالحًا.','Conversion impossible. Choisissez un JPG ou PNG valide.','Could not prepare the photo. Choose a valid JPG or PNG.'));
      }
    }
    finally{if(mounted){setState(()=>_busy=false);await _load();}}
  }
  Future<void> _editItem(Map<String,dynamic> i,List<Map<String,dynamic>> categories,int cap)async{
    if(_busy||(!widget.admin&&!_ownerEditable))return;
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_ItemFeaturesDialog(language:widget.language,admin:widget.admin,item:i,categories:categories,cap:cap));
    if(result==null||!mounted)return;
    final args=<String,dynamic>{'p_partner':widget.partnerId,'p_item':i['id'],'p_expected':i['revision'],'p_category':result['category']};
    if(widget.admin){args['p_approve']=result['approve'];await _mutation('deligo_food_admin_item_features',args);}
    else{args['p_discount']=result['discount'];await _mutation('deligo_food_item_features',args);}
  }
  Widget _photoPanel(Map<String,dynamic> row,{required bool store}){
    final target=store?widget.partnerId:row['id'];
    final has=row['photo_version'] is String;
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      FoodPhoto(target:target,version:row['photo_version'],width:94,height:84,icon:store?Icons.storefront_outlined:Icons.restaurant_outlined),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(_photoState(widget.language,row['photo_status'])),
        if(!widget.admin)Wrap(spacing:6,children:[
          OutlinedButton.icon(onPressed:_busy||!_ownerEditable?null:()=>_photo(row,store:store),icon:const Icon(Icons.add_photo_alternate_outlined),label:Text(t('اختيار صورة','Choisir photo','Choose photo'))),
          if(has)TextButton(onPressed:_busy||!_ownerEditable?null:()=>_photo(row,store:store,remove:true),child:Text(t('حذف','Supprimer','Remove'))),
        ])
        else if(has)Wrap(spacing:8,children:[
          if(row['photo_status']!='approved')FilledButton(onPressed:_busy?null:()=>_mutation('deligo_food_admin_photo',{'p_target':target,'p_version':row['photo_version'],'p_approve':true}),child:Text(t('اعتماد الصورة','Approuver','Approve photo'))),
          if(row['photo_status']!='rejected')OutlinedButton(onPressed:_busy?null:()=>_mutation('deligo_food_admin_photo',{'p_target':target,'p_version':row['photo_version'],'p_approve':false}),child:Text(t('إخفاء','Masquer','Hide'))),
        ]),
      ])),
    ]);
  }
  @override Widget build(BuildContext context){
    final d=_data;
    final f=d==null?<String,dynamic>{}:foodMap(d['features']);
    final categories=d==null?<Map<String,dynamic>>[]:foodList(d['categories']);
    final allItems=d==null?<Map<String,dynamic>>[]:foodList(d['items']);
    final items=widget.focusItemId==null?allItems:allItems.where((i)=>i['id']==widget.focusItemId).toList();
    final cap=(f['max_discount_pct'] as num?)?.toInt()??0;
    return Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
      appBar:AppBar(title:Text(t('الصور والعروض','Photos et promotions','Photos and promotions')),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_notice!=null)Text(_notice!),
        if(_failed)Text(t('تعذر تحميل البيانات أو ليس لديك صلاحية.','Accès ou données indisponibles.','Data or access unavailable.')),
        if(d!=null)...[
          Text(d['name'].toString(),style:Theme.of(context).textTheme.headlineSmall),
          Text(t('الصور بحاجة إلى اعتماد. العرض على سعر الوجبة فقط، وليس رسوم التوصيل.','Photos soumises à approbation. Réduction sur le plat uniquement.','Photos require approval. Discounts apply to food, not delivery.')),
          Text(t('أقصى خصم','Réduction maximale','Maximum discount')+': $cap%'),
          if(f['photos_enabled']!=true)Text(t('عرض الصور للزبائن معطّل حاليًا.','Photos client désactivées.','Customer photos are disabled.')),
          if(f['promotions_enabled']!=true)Text(t('العروض غير مفعّلة للزبائن.','Promotions client désactivées.','Customer promotions are disabled.')),
          const SizedBox(height:12),
          if(widget.focusItemId==null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(t('صورة المطعم','Photo restaurant','Restaurant photo'),style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:8),_photoPanel(foodMap(d['photo']),store:true),
            if((foodMap(d['rating'])['rating_count'] as num? ??0)>0)Text("★ ${foodMap(d['rating'])['rating_avg']} (${foodMap(d['rating'])['rating_count']})"),
          ]))),
          for(final i in items)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(i['name'].toString(),style:Theme.of(context).textTheme.titleLarge),
            Text("${i['price_dzd']} DZD → ${i['effective_price_dzd']} DZD"),
            Text(t('الخصم المطلوب','Réduction demandée','Requested discount')+": ${i['discount_requested_pct']}% · "+t('المعتمد','Approuvée','Approved')+": ${i['discount_approved_pct']}%"),
            const SizedBox(height:8),_photoPanel(i,store:false),
            const SizedBox(height:8),
            OutlinedButton.icon(onPressed:_busy||(!widget.admin&&!_ownerEditable)?null:()=>_editItem(i,categories,cap),icon:const Icon(Icons.edit_outlined),label:Text(t('التصنيف والخصم','Catégorie et remise','Category and discount'))),
          ]))),
          if(items.isEmpty)Text(t('أضف وجبات من قائمة المطعم أولًا.','Ajoutez des plats dans le menu.','Add items in the restaurant menu first.')),
        ],
      ]),
    ));
  }
}
class _ItemFeaturesDialog extends StatefulWidget{
  const _ItemFeaturesDialog({required this.language,required this.admin,required this.item,required this.categories,required this.cap});
  final int language,cap;final bool admin;
  final Map<String,dynamic> item;
  final List<Map<String,dynamic>> categories;
  @override State<_ItemFeaturesDialog> createState()=>_ItemFeaturesDialogState();
}
class _ItemFeaturesDialogState extends State<_ItemFeaturesDialog>{
  late String _category=widget.item['category_id']?.toString()??'';
  late final _discount=TextEditingController(text:widget.item['discount_requested_pct'].toString());
  late bool _approve=widget.item['discount_approved_pct']==widget.item['discount_requested_pct']&&(widget.item['discount_requested_pct'] as num)>0;
  String? _error;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){_discount.dispose();super.dispose();}
  void _save(){
    final pct=int.tryParse(_discount.text.trim());
    if(!widget.admin&&(pct==null||pct<0||pct>90||(pct>widget.cap&&pct!=widget.item['discount_requested_pct']))){
      setState(()=>_error=t('راجع نسبة الخصم.','Vérifiez le pourcentage.','Check the discount percentage.'));return;
    }
    Navigator.pop(context,{'category':_category.isEmpty?null:_category,'approve':_approve,'discount':pct});
  }
  @override Widget build(BuildContext context){
    final options=widget.categories.where((c)=>c['enabled']==true||c['id']==_category).toList();
    return AlertDialog(title:Text(widget.item['name'].toString()),content:SizedBox(width:400,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(isExpanded:true,value:options.any((c)=>c['id']==_category)?_category:'',
        decoration:InputDecoration(labelText:t('التصنيف','Catégorie','Category')),
        items:[DropdownMenuItem(value:'',child:Text(t('دون تصنيف','Sans catégorie','Uncategorized'))),for(final c in options)DropdownMenuItem(value:c['id'].toString(),child:Text(foodCategoryLabel(c,widget.language),overflow:TextOverflow.ellipsis))],
        onChanged:(v)=>setState(()=>_category=v??'')),
      if(widget.admin)CheckboxListTile(contentPadding:EdgeInsets.zero,value:_approve,onChanged:(v)=>setState(()=>_approve=v??false),
        title:Text(t('اعتماد الخصم المطلوب','Approuver la réduction','Approve requested discount')+": ${widget.item['discount_requested_pct']}%"))
      else TextField(controller:_discount,keyboardType:TextInputType.number,maxLength:2,decoration:InputDecoration(labelText:t('نسبة الخصم المطلوبة %','Réduction demandée %','Requested discount %'),helperText:t('الحد الأقصى','Maximum','Maximum')+": ${widget.cap}%")),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:_save,child:Text(t('حفظ','Enregistrer','Save')))]);
  }
}

/// Global moderation and configurable features in the existing Deligo Admin portal.
class FoodFeaturesAdminPage extends StatefulWidget{
  const FoodFeaturesAdminPage({super.key,required this.language});
  final int language;
  @override State<FoodFeaturesAdminPage> createState()=>_FoodFeaturesAdminPageState();
}
class _FoodFeaturesAdminPageState extends State<FoodFeaturesAdminPage>{
  Map<String,dynamic>? _data;
  bool _busy=false,_failed=false;
  String? _notice;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final d=foodMap(await _rpc('deligo_food_admin_features'));
      if(mounted)setState((){_data=d['allowed']==true?d:null;_failed=d['allowed']!=true;});
    }catch(_){if(mounted)setState((){_data=null;_failed=true;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _mutate(String name,Map<String,dynamic> p)async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{final r=await _rpc(name,p);if(mounted)setState(()=>_notice=_message(widget.language,r));}
    catch(_){if(mounted)setState(()=>_notice=_message(widget.language,null));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted)await _load();
  }
  Future<void> _saveSettings(Map<String,dynamic> f,{bool? photos,bool? promotions,bool? ratings,int? cap})=>_mutate('deligo_food_admin_settings',{
    'p_expected':f['revision'],'p_photos':photos??f['photos_enabled'],'p_promotions':promotions??f['promotions_enabled'],
    'p_ratings':ratings??f['ratings_enabled'],'p_cap':cap??f['max_discount_pct'],
  });
  Future<void> _editSettings(Map<String,dynamic> f)async{
    final cap=await showDialog<int>(context:context,builder:(_)=>_DiscountLimitDialog(language:widget.language,initial:(f['max_discount_pct'] as num).toInt()));
    if(cap!=null&&mounted)await _saveSettings(f,cap:cap);
  }
  Future<void> _editCategory([Map<String,dynamic>? row])async{
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_CategoryDialog(language:widget.language,row:row));
    if(!mounted||result==null)return;
    await _mutate('deligo_food_admin_category',{'p_id':row?['id'],'p_expected':row?['revision'],'p_ar':result['ar'],'p_fr':result['fr'],'p_en':result['en'],'p_enabled':result['enabled']});
  }
  Widget _panel(List<Widget> children)=>Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children)));
  @override Widget build(BuildContext context){
    final d=_data;
    final f=d==null?<String,dynamic>{}:foodMap(d['features']);
    final cats=d==null?<Map<String,dynamic>>[]:foodList(d['categories']);
    final ratings=d==null?<Map<String,dynamic>>[]:foodList(d['ratings']);
    return Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
      appBar:AppBar(title:Text(t('إدارة كتالوج الطعام','Gestion catalogue repas','Food catalog settings')),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(_busy)const LinearProgressIndicator(),
        if(_notice!=null)Text(_notice!),
        if(_failed)Text(t('تعذر تحميل الإعدادات.','Paramètres indisponibles.','Settings unavailable.')),
        if(d!=null)...[
          _panel([
            Text(t('التحكم العام','Réglages généraux','Global settings'),style:Theme.of(context).textTheme.titleLarge),
            SwitchListTile(title:Text(t('عرض الصور المعتمدة','Afficher photos approuvées','Show approved photos')),value:f['photos_enabled']==true,onChanged:_busy?null:(v)=>_saveSettings(f,photos:v)),
            SwitchListTile(title:Text(t('تفعيل العروض المعتمدة','Activer promotions approuvées','Enable approved promotions')),value:f['promotions_enabled']==true,onChanged:_busy?null:(v)=>_saveSettings(f,promotions:v)),
            SwitchListTile(title:Text(t('التقييمات بعد التسليم','Notes après livraison','Ratings after delivery')),value:f['ratings_enabled']==true,onChanged:_busy?null:(v)=>_saveSettings(f,ratings:v)),
            Text(t('الحد الأقصى للخصم','Réduction maximale','Maximum discount')+": ${f['max_discount_pct']}%"),
            OutlinedButton(onPressed:_busy?null:()=>_editSettings(f),child:Text(t('تعديل الحد الأقصى','Modifier la limite','Edit discount limit'))),
            Text(t('الخصم الذي يتجاوز الحد لا يُطبق. الأسعار المؤكدة سابقًا لا تتغير.','Les remises dépassant la limite sont suspendues. Prix confirmés préservés.','Discounts above the cap are inactive. Previously confirmed prices stay unchanged.')),
          ]),
          const SizedBox(height:8),
          _panel([
            Row(children:[Expanded(child:Text(t('تصنيفات الوجبات','Catégories','Food categories'),style:Theme.of(context).textTheme.titleLarge)),
              FilledButton.icon(onPressed:_busy?null:()=>_editCategory(),icon:const Icon(Icons.add),label:Text(t('تصنيف','Catégorie','Category')))]),
            for(final c in cats)ListTile(contentPadding:EdgeInsets.zero,title:Text(foodCategoryLabel(c,widget.language)),subtitle:Text(c['enabled']==true?t('مفعّل','Actif','Enabled'):t('مخفي','Masqué','Hidden')),
              trailing:IconButton(onPressed:_busy?null:()=>_editCategory(c),icon:const Icon(Icons.edit_outlined))),
            Text(t('إخفاء التصنيف لا يحذف الوجبات؛ تبقى في القائمة دون تصنيف.','Masquer une catégorie conserve les plats sans catégorie.','Hiding a category keeps dishes available as uncategorized.')),
          ]),
          const SizedBox(height:8),
          _panel([
            Text(t('مراجعة التقييمات','Modération des notes','Rating moderation'),style:Theme.of(context).textTheme.titleLarge),
            Text(t('تُنشر النجوم المعتمدة فقط دون هوية الزبون. التعليقات للمراجعة الداخلية.','Seules les notes approuvées sont affichées. Commentaires internes.','Only approved star ratings appear publicly; comments are internal.')),
            if(ratings.isEmpty)Text(t('لا توجد تقييمات بعد.','Aucun avis.','No ratings yet.')),
            for(final r in ratings)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text("${r['store_name']} · ★ ${r['stars']}/5",style:Theme.of(context).textTheme.titleMedium),
              Text(_ratingState(widget.language,r['status'])),
              if(r['comment']?.toString().isNotEmpty==true)Text(r['comment'].toString()),
              Wrap(spacing:8,children:[
                if(r['status']!='approved')FilledButton(onPressed:_busy?null:()=>_mutate('deligo_food_admin_rating',{'p_order':r['order_id'],'p_expected':r['revision'],'p_approve':true}),child:Text(t('اعتماد','Approuver','Approve'))),
                if(r['status']!='hidden')OutlinedButton(onPressed:_busy?null:()=>_mutate('deligo_food_admin_rating',{'p_order':r['order_id'],'p_expected':r['revision'],'p_approve':false}),child:Text(t('إخفاء','Masquer','Hide'))),
              ]),
            ]))),
          ]),
        ],
      ]),
    ));
  }
}
class _DiscountLimitDialog extends StatefulWidget{
  const _DiscountLimitDialog({required this.language,required this.initial});
  final int language,initial;
  @override State<_DiscountLimitDialog> createState()=>_DiscountLimitDialogState();
}
class _DiscountLimitDialogState extends State<_DiscountLimitDialog>{
  late double _v=widget.initial.toDouble();
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(t('الحد الأقصى للخصم','Réduction maximale','Maximum discount')),content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text("${_v.round()}%",style:Theme.of(context).textTheme.headlineMedium),
    Slider(value:_v,min:0,max:90,divisions:90,label:_v.round().toString(),onChanged:(v)=>setState(()=>_v=v)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(context,_v.round()),child:Text(t('حفظ','Enregistrer','Save')))]);
}
class _CategoryDialog extends StatefulWidget{
  const _CategoryDialog({required this.language,required this.row});
  final int language;final Map<String,dynamic>? row;
  @override State<_CategoryDialog> createState()=>_CategoryDialogState();
}
class _CategoryDialogState extends State<_CategoryDialog>{
  late final _ar=TextEditingController(text:widget.row?['name_ar']?.toString()??'');
  late final _fr=TextEditingController(text:widget.row?['name_fr']?.toString()??'');
  late final _en=TextEditingController(text:widget.row?['name_en']?.toString()??'');
  late bool _enabled=widget.row?['enabled']!=false;
  String? _error;
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  @override void dispose(){_ar.dispose();_fr.dispose();_en.dispose();super.dispose();}
  Widget _field(TextEditingController c,String label)=>TextField(controller:c,maxLength:60,decoration:InputDecoration(labelText:label));
  void _save(){
    final a=_ar.text.trim(),f=_fr.text.trim(),e=_en.text.trim();
    if([a,f,e].any((v)=>v.length<2)){setState(()=>_error=t('أدخل الأسماء باللغات الثلاث','Saisissez les trois noms','Enter all three labels'));return;}
    Navigator.pop(context,{'ar':a,'fr':f,'en':e,'enabled':_enabled});
  }
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(t('التصنيف','Catégorie','Category')),
    content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      _field(_ar,'العربية'),_field(_fr,'Français'),_field(_en,'English'),
      SwitchListTile(title:Text(t('مفعّل','Actif','Enabled')),value:_enabled,onChanged:(v)=>setState(()=>_enabled=v)),
      if(_error!=null)Text(_error!),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:_save,child:Text(t('حفظ','Enregistrer','Save')))]);
}
