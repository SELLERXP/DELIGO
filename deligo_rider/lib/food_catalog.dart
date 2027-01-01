import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'food_orders.dart';
import 'food_photo.dart';
import 'map_appearance.dart';
import 'place_search.dart';
import 'address_service.dart';
import 'ride_request_service.dart';
import 'deligo_design.dart';
import 'deligo_gps.dart';

List<Map<String,dynamic>> _extras(Map<String,dynamic> i)=>i['extras'] is List?foodList(i['extras']):[];
List<Map<String,dynamic>> _chosenExtras(Map<String,dynamic> i)=>i['addons'] is List?foodList(i['addons']):[];
String _hoursText(num m)=>"${(m.toInt()~/60).toString().padLeft(2,'0')}:${(m.toInt()%60).toString().padLeft(2,'0')}";


class FoodCatalogPage extends StatefulWidget {
  const FoodCatalogPage({super.key,required this.language});
  final int language;
  @override State<FoodCatalogPage> createState()=>_FoodCatalogPageState();
}
class _FoodCatalogPageState extends State<FoodCatalogPage> {
  bool _busy=false,_failed=false,_enabled=false,_ordering=false;
  List<Map<String,dynamic>> _partners=[],_categories=[];
  final _search=TextEditingController();
  final _restaurantsKey=GlobalKey();
  String? _category;
  bool _offersOnly=false,_favoritesOnly=false,_favoritesReady=false,_openOnly=false;
  Set<String> _favorites={};
  String? _favoriteBusy,_favoriteMessage;
  bool _canOrder(Map<String,dynamic> p)=>_ordering&&foodStoreIsOpen(p);
  List<Map<String,dynamic>> get _visible{
    final q=_search.text.trim().toLowerCase();
    return _partners.where((p){
      if(_favoritesOnly&&!_favorites.contains(p['id']))return false;
      if(_openOnly&&!foodStoreIsOpen(p))return false;
      final items=foodList(p['menu']);
      final selected=items.where((i)=>(_category==null||i['category_id']==_category)&&(!_offersOnly||(i['base_price_dzd'] is num&&(i['base_price_dzd'] as num)>(i['price_dzd'] as num)))).toList();
      if(selected.isEmpty)return false;
      if(q.isEmpty)return true;
      return "${p['name']} ${p['address_label']}".toLowerCase().contains(q)||selected.any((i)=>"${i['name']} ${i['description']}".toLowerCase().contains(q));
    }).toList()..sort((a,b)=>(foodStoreIsOpen(b)?1:0).compareTo(foodStoreIsOpen(a)?1:0));
  }
  @override void dispose(){_search.dispose();super.dispose();}
  String t(String ar,String fr,String en)=>foodText(widget.language,ar,fr,en);
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy||_favoriteBusy!=null)return;setState(()=>_busy=true);
    try{
      final data=foodMap(await Supabase.instance.client.rpc('deligo_rider_food_catalog').timeout(const Duration(seconds:15)));
      final rows=foodList(data['partners']);
      final cats=data['categories'] is List?foodList(data['categories']):<Map<String,dynamic>>[];
      if(mounted)setState((){_enabled=data['enabled']==true;_ordering=data['ordering_enabled']==true;_partners=_enabled?rows:[];_categories=cats;
        if(!_categories.any((c)=>c['id']==_category))_category=null;
        _failed=false;});
      await _loadFavorites();
    }catch(_){if(mounted)setState((){_failed=true;_partners=[];_categories=[];_category=null;_enabled=false;_ordering=false;});}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _loadFavorites()async{
    try{
      final data=foodMap(await Supabase.instance.client.rpc('deligo_food_favorites').timeout(const Duration(seconds:10)));
      if(data['allowed']!=true||data['partners'] is! List)throw const FormatException('Favorites unavailable');
      if(mounted)setState((){_favorites=(data['partners'] as List).whereType<String>().toSet();_favoritesReady=true;_favoriteMessage=null;});
    }catch(_){if(mounted)setState((){_favoritesReady=false;_favoritesOnly=false;_favorites={};_favoriteMessage=t('تعذر تحميل المفضلة.','Favoris indisponibles.','Favorites unavailable.');});}
  }
  Future<void> _toggleFavorite(String id)async{
    if(_busy||_favoriteBusy!=null||!_favoritesReady)return;
    final next=!_favorites.contains(id);
    setState(()=>_favoriteBusy=id);
    try{
      final result=await Supabase.instance.client.rpc('deligo_food_set_favorite',params:{'p_partner':id,'p_favorite':next}).timeout(const Duration(seconds:12));
      if(mounted&&result=='updated')setState((){if(next){_favorites.add(id);}else{_favorites.remove(id);}_favoriteMessage=null;});
      else if(mounted)setState(()=>_favoriteMessage=foodResult(widget.language,result));
    }catch(_){if(mounted)setState(()=>_favoriteMessage=t('تعذر تأكيد حفظ المفضلة. حدّث الصفحة.','Enregistrement incertain. Actualisez.','Favorite save unconfirmed. Refresh.'));}
    finally{if(mounted)setState(()=>_favoriteBusy=null);}
  }
  Future<void> _openCheckout(Map<String,dynamic> restaurant,{Map<String,int> initialQty=const {}}) async {
    if(_busy)return;
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodCheckout(
      language:widget.language,restaurant:restaurant,ordering:_canOrder(restaurant),initialQty:initialQty)));
    if(mounted)await _load();
  }
  void _orders()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodOrdersPage(language:widget.language,role:'rider',onReorder:_openFoodReorder)));
  @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
    backgroundColor:deligoPaper,
    appBar:AppBar(backgroundColor:deligoPaper,title:Text(t('الوجبات','Repas','Food'),style:const TextStyle(fontWeight:FontWeight.w800)),actions:[IconButton(onPressed:_orders,tooltip:t('طلباتي','Mes commandes','My orders'),icon:const Icon(Icons.receipt_long_outlined)),IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      const SizedBox(height:8),Text(t('طلبات تجريبية فقط — دون دفع حقيقي.','Commandes test uniquement — aucun paiement réel.','Test orders only — no real payment.')),
      if(_busy)const LinearProgressIndicator(),
      if(_failed)Text(t('تعذر الاتصال بالكتالوج.','Catalogue indisponible.','Could not load the catalog.')),
      if(!_busy&&!_failed&&!_enabled)Text(t('لم يفعّل المدير الكتالوج بعد.','Le catalogue est désactivé.','The catalog is disabled.')),
      if(_enabled&&!_ordering)Text(t('يمكن تصفح القوائم، استقبال الطلبات غير مفعّل.','Menus disponibles, commandes désactivées.','Browse menus; ordering disabled.')),
      if(!_busy&&_enabled&&_partners.isEmpty)Text(t('لا توجد مطاعم معتمدة بقائمة متاحة بعد.','Aucun restaurant agréé avec menu disponible.','No approved restaurants with an available menu yet.')),
      if(_enabled)...[
        const SizedBox(height:12),
        TextField(controller:_search,onChanged:(_)=>setState((){}),decoration:InputDecoration(
          prefixIcon:const Icon(Icons.search),hintText:t('ابحث عن مطعم أو وجبة','Chercher restaurant ou plat','Search restaurant or dish'),border:const OutlineInputBorder(),
          suffixIcon:_search.text.isEmpty?null:IconButton(onPressed:()=>setState(()=>_search.clear()),icon:const Icon(Icons.clear)))),
        const SizedBox(height:10),
        Wrap(spacing:7,runSpacing:5,children:[
          FilterChip(label:Text(t('المفتوحة الآن','Ouverts maintenant','Open now')),selected:_openOnly,onSelected:(v)=>setState(()=>_openOnly=v)),
          ChoiceChip(label:Text(t('الكل','Tout','All')),selected:_category==null,onSelected:(_)=>setState(()=>_category=null)),
          for(final c in _categories)ChoiceChip(label:Text(foodCategoryLabel(c,widget.language)),selected:_category==c['id'],onSelected:(v)=>setState(()=>_category=v?c['id'].toString():null)),
          FilterChip(label:Text(t('العروض','Offres','Offers')),selected:_offersOnly,onSelected:(v)=>setState(()=>_offersOnly=v),avatar:const Icon(Icons.local_offer_outlined,size:16)),
          FilterChip(label:Text(t('المفضلة','Favoris','Favorites')),selected:_favoritesOnly,onSelected:_favoritesReady?(v)=>setState(()=>_favoritesOnly=v):null,avatar:const Icon(Icons.favorite_border,size:16)),
        ]),
        const SizedBox(height:12),
        if(_visible.isNotEmpty)
          Material(color:deligoMidnight,borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,
            child:InkWell(onTap:()=>_openCheckout(_visible.first),child:Row(children:[
              Expanded(child:Padding(padding:const EdgeInsets.all(16),child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
                  Text(t('اكتشف: ','À découvrir : ','Discover: ')+_visible.first['name'].toString(),maxLines:2,overflow:TextOverflow.ellipsis,
                    style:const TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w800)),
                  const SizedBox(height:8),
                  Text(t('اكتشف القائمة','Découvrir le menu','Explore the menu'),
                    style:const TextStyle(color:Color(0xFFD7F5E7))),
                  const SizedBox(height:8),const CircleAvatar(radius:19,backgroundColor:Colors.white,
                    foregroundColor:deligoGreen,child:Icon(Icons.arrow_forward_rounded)),
                ]))),
              SizedBox(width:124,height:142,child:_visible.first['photo_version'] is String
                ?FoodPhoto(target:_visible.first['id'],version:_visible.first['photo_version'],width:124,height:142,icon:Icons.storefront_outlined)
                :Image.asset('assets/deligo_launch/food.png',fit:BoxFit.contain,errorBuilder:(_,error,stack)=>
                  const Icon(Icons.restaurant,color:deligoEmerald,size:44))),
            ])),
          ),
        const SizedBox(height:12),
        if(_favoriteMessage!=null)Text(_favoriteMessage!),
        Text(t('المطاعم','Restaurants','Restaurants'),key:_restaurantsKey,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),
        const SizedBox(height:6),
        if(!_busy&&_partners.isNotEmpty&&_visible.isEmpty)Text(t('لا توجد نتائج مطابقة.','Aucun résultat.','No matching results.')),
        for(final restaurant in _visible)Card(child:InkWell(
          borderRadius:BorderRadius.circular(12),
          onTap:()=>_openCheckout(restaurant),
          child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
            ClipRRect(borderRadius:BorderRadius.circular(12),child:FoodPhoto(target:restaurant['id'],version:restaurant['photo_version'],width:82,height:80,icon:Icons.storefront_outlined)),
            const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(restaurant['name'].toString(),style:Theme.of(context).textTheme.titleMedium),
              Text(restaurant['address_label'].toString(),maxLines:2,overflow:TextOverflow.ellipsis),
              Text(foodStoreIsOpen(restaurant)?t('مفتوح الآن','Ouvert maintenant','Open now'):
                restaurant['accepting_orders']!=true?t('لا يستقبل الطلبات','Fermé aux commandes','Not accepting orders'):t('مغلق حسب الجدول','Fermé selon horaires','Closed by schedule'),
                style:TextStyle(color:foodStoreIsOpen(restaurant)?deligoGreen:Theme.of(context).colorScheme.error,fontWeight:FontWeight.w700)),
              if(restaurant['prep_minutes'] is num)Text(t('تحضير تقريبي','Préparation estimée','Estimated prep')+": ${restaurant['prep_minutes']} "+t('دقيقة','min','min')),
              if((restaurant['rating_count'] as num? ??0)>0)Text("★ ${restaurant['rating_avg']} (${restaurant['rating_count']})",style:const TextStyle(color:Color(0xFF986515),fontWeight:FontWeight.w600)),
              if(foodList(restaurant['menu']).any((i)=>i['base_price_dzd'] is num&&(i['base_price_dzd'] as num)>(i['price_dzd'] as num)))
                Text(t('عروض متاحة','Offres disponibles','Offers available'),style:const TextStyle(color:Color(0xFF075F54),fontWeight:FontWeight.w600)),
            ])),
            IconButton(tooltip:t('المفضلة','Favoris','Favorite'),onPressed:_favoritesReady&&!_busy&&_favoriteBusy==null?()=>_toggleFavorite(restaurant['id'].toString()):null,
              icon:Icon(_favorites.contains(restaurant['id'])?Icons.favorite:Icons.favorite_border,color:_favorites.contains(restaurant['id'])?Colors.red:const Color(0xFF075F54))),
          ])),
        )),
        if(_visible.isNotEmpty)...[
          const SizedBox(height:16),
          Text(t('من القائمة','À la carte','From the menu'),style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),
          const SizedBox(height:8),
          LayoutBuilder(builder:(context,constraints){
            final cols=constraints.maxWidth>=580?3:2;
            final width=(constraints.maxWidth-(cols-1)*10)/cols;
            final offers=<({Map<String,dynamic> restaurant,Map<String,dynamic> item})>[
              for(final restaurant in _visible)
                for(final item in foodList(restaurant['menu']))
                  if(item['available']!=false&&(_category==null||item['category_id']==_category)&&
                    (!_offersOnly||(item['base_price_dzd'] is num&&item['price_dzd'] is num&&(item['base_price_dzd'] as num)>(item['price_dzd'] as num))))
                    (restaurant:restaurant,item:item),
            ].take(12);
            return Wrap(spacing:10,runSpacing:10,children:[
              for(final offer in offers)SizedBox(width:width,child:Card(margin:EdgeInsets.zero,clipBehavior:Clip.antiAlias,
                child:InkWell(onTap:()=>_openCheckout(offer.restaurant,
                  initialQty:_canOrder(offer.restaurant)?{offer.item['id'].toString():1}:const {}),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  FoodPhoto(target:offer.item['id'],version:offer.item['photo_version'],width:width,height:112),
                  Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(offer.item['name'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w800)),
                    Text(offer.restaurant['name'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:deligoMuted)),
                    Row(children:[Expanded(child:Text("${offer.item['price_dzd']} DA",style:const TextStyle(fontSize:17,fontWeight:FontWeight.w800))),
                      Icon(_canOrder(offer.restaurant)?Icons.add_circle:Icons.arrow_forward,color:deligoGreen,size:25)]),
                  ])),
                ])))),
            ]);
          }),
        ],
      ],
    ]),
  ));
}

Future<void> _openFoodReorder(BuildContext context,Map<String,dynamic> previous,int language)async{
  String t(String a,String f,String e)=>foodText(language,a,f,e);
  try{
    final data=foodMap(await Supabase.instance.client.rpc('deligo_rider_food_catalog').timeout(const Duration(seconds:15)));
    if(!context.mounted)return;
    Map<String,dynamic>? restaurant;
    if(data['enabled']==true&&data['ordering_enabled']==true){
      for(final p in foodList(data['partners'])){if(p['id']==previous['partner_id'])restaurant=p;}
    }
    if(restaurant==null||!foodStoreIsOpen(restaurant)||foodRestaurantPoint(restaurant)==null){
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text(t('المطعم غير متاح للطلبات الآن.','Restaurant indisponible.','Restaurant is not available for orders.'))));
      return;
    }
    final store=restaurant;
    final available={for(final i in foodList(store['menu']))if(i['available']!=false)i['id'].toString():i};
    final qty=<String,int>{};final extras=<String,Set<String>>{};var missing=0;
    for(final i in foodList(previous['items'])){
      final id=i['id']?.toString()??'';
      final n=(i['qty'] as num?)?.toInt()??0;
      final current=available[id];
      if(current!=null&&n>=1&&n<=10&&qty.length<20){
        qty[id]=n;
        final valid=_extras(current).map((e)=>e['id'].toString()).toSet();
        for(final e in _chosenExtras(i)){
          final eid=e['id'].toString();
          if(valid.contains(eid)){extras.putIfAbsent(id,()=> <String>{}).add(eid);}else{missing++;}
        }
      }else{missing++;}
    }
    if(!context.mounted)return;
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>FoodCheckout(language:language,restaurant:store,ordering:true,initialQty:qty,initialExtras:extras,reorderNotice:true,unavailableItems:missing)));
  }catch(_){
    if(context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text(t('تعذر إعادة فتح القائمة الحالية.','Menu actuel indisponible.','Current menu unavailable.'))));
  }
}
bool foodStoreIsOpen(Map<String,dynamic> restaurant)=>restaurant['accepting_orders']==true&&restaurant['hours_open']==true;

LatLng? foodRestaurantPoint(Map<String,dynamic> restaurant){
  final lat=restaurant['latitude'],lon=restaurant['longitude'];
  if(lat is! num||lon is! num)return null;
  final point=LatLng(lat.toDouble(),lon.toDouble());
  return PlaceResult.validPoint(point)?point:null;
}

class FoodCheckout extends StatefulWidget{
  const FoodCheckout({super.key,required this.language,required this.restaurant,required this.ordering,this.initialQty=const {},this.initialExtras=const {},this.reorderNotice=false,this.unavailableItems=0});
  final int language;final Map<String,dynamic> restaurant;final bool ordering;
  final Map<String,int> initialQty;final Map<String,Set<String>> initialExtras;final bool reorderNotice;final int unavailableItems;
  @override State<FoodCheckout> createState()=>_FoodCheckoutState();
}
class _FoodCheckoutState extends State<FoodCheckout>{
  static const _key=String.fromEnvironment('GEOAPIFY_API_KEY');
  late final _qty=<String,int>{for(final i in _items)if(i['available']!=false&&
    (widget.initialQty[i['id']]??0)>0&&widget.initialQty[i['id']]! <= 10)i['id'].toString():widget.initialQty[i['id']]!};
  late final _selectedExtras={for(final e in widget.initialExtras.entries)e.key:Set<String>.of(e.value)};
  final _couponCode=TextEditingController();
  final _scroll=ScrollController();
  final _mapHost=GlobalKey();
  final _controller=MapController();
  late final LatLng? _store=foodRestaurantPoint(widget.restaurant);
  late final _items=foodList(widget.restaurant['menu']);
  String _clientId=newRideRequestId();
  LatLng? _destination;
  String? _address,_message;
  Map<String,dynamic>? _quote;  bool _busy=false,_ready=false,_tileFailed=false,_confirmationUncertain=false;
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
  String t(String a,String f,String e)=>foodText(widget.language,a,f,e);
  bool get _orderAllowed=>widget.ordering&&foodStoreIsOpen(widget.restaurant)&&_store!=null;
  bool get _editable=>_orderAllowed&&!_busy&&_quote==null;
  String get _closedReason=>_store==null?
    t('عنوان المطعم غير صالح. اطلب من صاحب المطعم تصحيح الموقع.','Position du restaurant invalide. Demandez sa correction.','Restaurant location is invalid. Ask the owner to correct it.'):
    widget.restaurant['hours_open']==false?
    t('المطعم مغلق حسب ساعات العمل','Restaurant fermé selon ses horaires','Restaurant closed by schedule'):
    widget.restaurant['accepting_orders']==false?
    t('المطعم لا يستقبل الطلبات الآن','Restaurant fermé aux commandes','Restaurant is not accepting orders'):
    t('الطلبات غير مفعلة من الإدارة','Commandes désactivées par le gestionnaire','Ordering disabled by admin');
  void _showMap(){
    if(_scroll.hasClients)_scroll.animateTo(0,duration:const Duration(milliseconds:250),curve:Curves.easeOut);
  }
  void _fitPins(){
    final store=_store,dest=_destination;
    if(!_ready||store==null||_mapHost.currentContext==null)return;
    if(dest==null||dest==store){_controller.move(store,16);return;}
    _controller.fitCamera(CameraFit.bounds(bounds:LatLngBounds.fromPoints([store,dest]),
      padding:const EdgeInsets.all(52),maxZoom:16));
  }
  int _unit(Map<String,dynamic> i)=>(i['price_dzd'] as num).toInt()+_extras(i)
    .where((e)=>_selectedExtras[i['id']]?.contains(e['id'])==true)
    .fold<int>(0,(sum,e)=>sum+(e['price_dzd'] as num).toInt());
  int get _estimate=>_items.fold<int>(0,(sum,i)=>sum+(_qty[i['id']]??0)*_unit(i));
  void _toggleExtra(String id,String extra,bool value){
    if(!_editable||(_qty[id]??0)==0)return;
    setState((){
      final selected=_selectedExtras.putIfAbsent(id,()=> <String>{});
      if(value){selected.add(extra);}else{selected.remove(extra);}
      _resetQuote();
    });
  }
  void _resetQuote(){_quote=null;_couponCode.clear();_clientId=newRideRequestId();_message=null;_confirmationUncertain=false;}
  void _change(String id,int quantity){
    if(!_editable||quantity<0||quantity>10||quantity>0&&!_qty.containsKey(id)&&_qty.length>=20)return;
    setState((){if(quantity==0){_qty.remove(id);_selectedExtras.remove(id);}else{_qty[id]=quantity;}_resetQuote();});
  }
  void _pick(LatLng point,{String? label,bool move=false}){
    if(!_editable)return;
    if(!PlaceResult.validPoint(point)){
      setState(()=>_message=t('اختر موقعًا داخل نطاق الجزائر التجريبي.','Choisissez un point dans la zone test en Algérie.','Choose a point within the Algerian test zone.'));
      return;
    }
    if(_store!=null&&const Distance().as(LengthUnit.Meter,_store,point)<20){
      setState(()=>_message=t('اختر موقع تسليم يبعد 20 مترًا على الأقل عن المطعم.','Choisissez un point à au moins 20 m du restaurant.','Choose a delivery point at least 20 m from the restaurant.'));
      return;
    }
    setState((){_destination=point;_address=label;_resetQuote();});
    if(move&&_ready)_fitPins();
  }
  Future<void> _locate()async{
    if(!_editable)return;setState(()=>_busy=true);
    LatLng? point;
    try{
      if(!await Geolocator.isLocationServiceEnabled())throw StateError('GPS off');
      var permission=await Geolocator.checkPermission();
      if(permission==LocationPermission.denied)permission=await Geolocator.requestPermission();
      if(permission!=LocationPermission.whileInUse&&permission!=LocationPermission.always)throw StateError('Denied');
      final p=await deligoReadGps(isActive:()=>mounted&&_busy,
        fallbackAccuracy:deligoPreviewAccuracy);
      if(!mounted)return;
      final candidate=LatLng(p.latitude,p.longitude);
      if(!PlaceResult.validPoint(candidate))throw StateError('Outside test zone');
      if(p.accuracy>deligoPreciseAccuracy){
        final accepted=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
          title:Text(t('موقع تقريبي','Position approximative','Approximate position')),
          content:Text(t('دقة الموقع:','Précision :','Accuracy:')+' ${p.accuracy.ceil()} m. '+
            t('تحقق من الدبوس وعدّل عنوان التسليم على الخريطة.','Vérifiez le repère et ajustez la livraison sur la carte.','Check the pin and adjust your delivery location on the map.')),
          actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('إلغاء','Annuler','Cancel'))),
            FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('عرض الدبوس','Afficher le repère','Show pin')))],
        ));
        if(accepted!=true)return;
      }
      point=candidate;
    }catch(_){if(mounted)setState(()=>_message=t('تعذر تحديد موقع دقيق. شغّل GPS أو حدد العنوان على الخريطة.','Position précise indisponible. Activez le GPS ou choisissez sur la carte.','Precise location unavailable. Enable GPS or choose on the map.'));}
    finally{if(mounted)setState(()=>_busy=false);}
    if(mounted&&point!=null)_pick(point,label:t('موقع الجهاز — تحقق من الدبوس','Position GPS — vérifiez le repère','Device position — verify pin'),move:true);
  }
  Future<void> _getQuote()async{
    final destination=_destination;
    if(!_editable||destination==null||_qty.isEmpty)return;
    setState((){_busy=true;_message=null;});
    try{
      final client=Supabase.instance.client;
      final session=client.auth.currentSession;if(session==null){setState(()=>_message=foodResult(widget.language,'sign_in_required'));return;}
      final response=await client.functions.invoke('smooth-service',headers:{'Authorization':'Bearer ${session.accessToken}'},body:{
        'action':'food_quote','partner_id':widget.restaurant['id'],'client_request_id':_clientId,
        'destination_lat':destination.latitude,'destination_lon':destination.longitude,
        'cart':_qty.entries.map((e)=>{'id':e.key,'qty':e.value,'addons':(_selectedExtras[e.key]??<String>{}).toList()}).toList(),
      }).timeout(const Duration(seconds:40));
      final result=foodMap(response.data);
      if(!mounted)return;
      if(result['result']!='ok'){
        setState(()=>_message=foodResult(widget.language,result['result']??result['error']));return;
      }
      final order=foodMap(result['order']);
      if(order['status']!='quoted'){
        _showOrders();return;
      }
      setState(()=>_quote=order);
      _couponCode.text=order['coupon_code']?.toString()??'';
    }on FunctionException catch(error){
      if(mounted)setState(()=>_message=foodResult(widget.language,foodQuoteFailureCode(error.details,error.status)));
    }catch(_){if(mounted)setState(()=>_message=t('تعذر الحصول على السعر. أعد المحاولة.','Devis indisponible. Réessayez.','Quote unavailable. Try again.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _showOrders(){
    if(!mounted)return;
    if(widget.reorderNotice){Navigator.of(context).pop();return;}
    final language=widget.language;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>FoodOrdersPage(language:language,role:'rider',onReorder:_openFoodReorder)));
  }
  Future<void> _coupon({bool remove=false})async{
    final q=_quote;if(q==null||_busy||_confirmationUncertain)return;
    final code=_couponCode.text.trim().toUpperCase();
    if(!remove&&!RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)){
      setState(()=>_message=t('أدخل كودًا صحيحًا.','Saisissez un code valide.','Enter a valid code.'));return;
    }
    setState((){_busy=true;_message=null;});
    try{
      final res=foodMap(await Supabase.instance.client.rpc('deligo_food_apply_coupon',params:{'p_id':q['id'],'p_expected':q['revision'],'p_code':remove?null:code}).timeout(const Duration(seconds:18)));
      if(!mounted)return;
      if(res['result']!='ok'){setState(()=>_message=foodResult(widget.language,res['result']));return;}
      final updated=foodMap(res['order']);
      if(updated['id']!=q['id']||updated['status']!='quoted')throw const FormatException('Quote changed');
      setState(()=>_quote=updated);
      _couponCode.text=updated['coupon_code']?.toString()??'';
    }catch(_){if(mounted)setState(()=>_message=t('لم نتأكد من تعديل الكوبون. اطلب عرض سعر جديد إذا تغيرت النسخة.','Modification du code non confirmée. Demandez un nouveau devis si nécessaire.','Coupon change unconfirmed. Get a new quote if needed.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _confirm()async{
    final q=_quote;if(_busy||q==null)return;
    setState((){_busy=true;_message=null;_confirmationUncertain=true;});
    try{
      final r=await Supabase.instance.client.rpc('deligo_rider_food_confirm_quote',params:{'p_id':q['id'],'p_expected':q['revision']}).timeout(const Duration(seconds:18));
      if(!mounted)return;
      if(r=='updated'){_showOrders();return;}
      setState((){_confirmationUncertain=false;_message=foodResult(widget.language,r);});
    }catch(_){if(mounted)setState(()=>_message=t('لم نتأكد من النتيجة. أعد التأكيد بنفس العرض أو راجع طلباتي.','Confirmation incertaine. Réessayez avec ce devis ou consultez vos commandes.','Confirmation uncertain. Retry this quote or check My orders.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override void dispose(){_couponCode.dispose();_scroll.dispose();_controller.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final q=_quote,p=_destination,store=_store;
    return Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
      appBar:AppBar(title:Text(widget.restaurant['name'].toString())),
      bottomNavigationBar:Material(color:Colors.white,elevation:3,child:SafeArea(top:false,child:Padding(
        padding:const EdgeInsets.fromLTRB(12,6,12,12),child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(!_orderAllowed)Text(_closedReason,key:const ValueKey('food-order-reason'),
              maxLines:3,style:TextStyle(color:Theme.of(context).colorScheme.error)),
            if(_message!=null)Text(_message!,key:const ValueKey('food-order-message'),
              maxLines:4,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
            if(_busy)const LinearProgressIndicator(),
            if(q==null&&_qty.isNotEmpty)Text(t('مجموع الوجبات فقط؛ التوصيل يحسب بعد تحديد العنوان.','Sous-total repas ; livraison après choix de l’adresse.','Meal subtotal; delivery calculated after address selection.'),style:const TextStyle(fontSize:12)),
            if(q!=null)Text(t('الوجبات','Repas','Items')+": ${q['subtotal_dzd']} DA · "+
              t('التوصيل','Livraison','Delivery')+": ${q['delivery_dzd']} DA",style:const TextStyle(fontSize:12)),
            FilledButton(key:const ValueKey('food-checkout-action'),
              onPressed:!_orderAllowed||_busy||_qty.isEmpty?null:q!=null?_confirm:p!=null?_getQuote:_showMap,
              child:Row(children:[const Icon(Icons.shopping_cart_outlined),const SizedBox(width:8),
                Expanded(child:Text(!_orderAllowed?t('الطلب غير متاح','Commande indisponible','Ordering unavailable'):
                  _qty.isEmpty?t('اختر وجبة أولاً','Choisir un plat','Choose a meal first'):
                  q!=null?t('تأكيد الطلب','Confirmer la commande','Confirm order'):
                  p!=null?t('احسب سعر التوصيل','Calculer le prix','Calculate delivery price'):
                    t('حدد عنوان التوصيل','Choisir la livraison','Choose delivery location'))),
                if(_qty.isNotEmpty)Text(q!=null?"${q['total_dzd']} DA":'$_estimate DA',style:const TextStyle(fontWeight:FontWeight.w800)),
              ])),
          ])))),
      body:ListView(controller:_scroll,padding:const EdgeInsets.all(16),children:[
        if(widget.restaurant['photo_version'] is String)FoodPhoto(target:widget.restaurant['id'],version:widget.restaurant['photo_version'],width:double.infinity,height:180,icon:Icons.storefront_outlined),
        if(widget.restaurant['open_minute'] is num&&widget.restaurant['close_minute'] is num)
          Text(t('ساعات العمل (توقيت الجزائر)','Horaires (Algérie)','Hours (Algeria)')+": ${_hoursText(widget.restaurant['open_minute'] as num)} – ${_hoursText(widget.restaurant['close_minute'] as num)}"),
        if(widget.restaurant['prep_minutes'] is num)Text(t('التحضير المقدر','Préparation estimée','Estimated preparation')+": ${widget.restaurant['prep_minutes']} "+t('دقيقة','min','min')),
        if(widget.reorderNotice)Text(t('أعيدت الوجبات المتوفرة إلى سلة جديدة بالأسعار الحالية. اختر موقع التسليم واطلب عرضًا جديدًا.','Plats disponibles ajoutés au nouveau panier aux prix actuels. Choisissez la livraison et demandez un devis.','Available dishes added to a new cart at current prices. Select delivery and get a new quote.')),
        if(widget.unavailableItems>0)Text(t('بعض الوجبات أو الإضافات السابقة غير متوفرة','Certains anciens articles sont indisponibles','Some previous items are unavailable')+": ${widget.unavailableItems}"),
        if((widget.restaurant['rating_count'] as num? ??0)>0)Text("★ ${widget.restaurant['rating_avg']} (${widget.restaurant['rating_count']})"),
        const SizedBox(height:12),
        Text(t('المطعم ومكان التوصيل','Restaurant et livraison','Restaurant and delivery'),
          style:Theme.of(context).textTheme.titleLarge),
        if(store!=null)...[
          ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.restaurant,color:deligoGreen),
            title:Text(widget.restaurant['name'].toString()),
            subtitle:Text(widget.restaurant['address_label']?.toString()??''),
            trailing:IconButton(tooltip:t('إظهار المطعم','Afficher le restaurant','Show restaurant'),
              onPressed:(){if(_ready&&_mapHost.currentContext!=null)_controller.move(store,16);},
              icon:const Icon(Icons.my_location,color:deligoGreen))),
          if(_orderAllowed)...[
            Text(t('اختر عنوان التسليم أو اضغط على الخريطة.','Choisissez l’adresse ou touchez la carte.','Search an address or tap the map.')),
            if(_key.trim().isNotEmpty)PlaceSearch(apiKey:_key,language:widget.language,enabled:_editable,target:1,
              targetLabel:t('عنوان التسليم','Adresse de livraison','Delivery address'),bias:_store,activePoint:p,activeLabel:_address,
              onSelected:(r)=>_pick(r.point,label:r.label,move:true)),
            OutlinedButton.icon(onPressed:_editable?_locate:null,icon:const Icon(Icons.my_location),
              label:Text(t('استخدام موقعي للتوصيل','Utiliser ma position','Use my delivery location'))),
          ],
          SizedBox(key:_mapHost,height:300,child:Directionality(textDirection:TextDirection.ltr,child:FlutterMap(
            key:const ValueKey('food-restaurant-map'),mapController:_controller,
            options:MapOptions(initialCenter:store,initialZoom:15,minZoom:4,maxZoom:18,
              onMapReady:(){_ready=true;if(_destination!=null)WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)_fitPins();});},onTap:(_,point)=>_pick(point)),
            children:[
              deligoTileLayer(geoapifyKey:_key,bright:_mapBright,revision:_mapTileRevision,onDiagnostic:_reportDeligoTileDiagnostic,packageName:'dz.deligo.deligo_rider',onError:(){if(mounted&&!_tileFailed)WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&!_tileFailed)setState(()=>_tileFailed=true);});}),
              MarkerLayer(markers:[
                Marker(point:store,width:44,height:44,child:const CircleAvatar(key:ValueKey('food-restaurant-marker'),
                  backgroundColor:deligoGreen,child:Icon(Icons.restaurant,color:Colors.white))),
                if(p!=null)Marker(point:p,width:40,height:40,child:const Icon(Icons.location_on,key:ValueKey('food-delivery-marker'),color:Colors.red,size:40)),
              ]),
            ],
          ))),
          if(_orderAllowed)OutlinedButton.icon(
            key:const ValueKey('food-map-center-action'),
            onPressed:_editable?(){
              if(_ready&&_mapHost.currentContext!=null){
                _pick(_controller.camera.center,label:t('مركز الخريطة','Centre de la carte','Map center'));
              }else{
                setState(()=>_message=t('انتظر تحميل الخريطة ثم حاول مجددًا.','Attendez le chargement de la carte.','Wait for the map to load, then try again.'));
              }
            }:null,icon:const Icon(Icons.add_location_alt_outlined),
            label:Text(t('استخدم مركز الخريطة بعد تحريكها','Utiliser le centre après déplacement','Use map center after moving map'))),
          DeligoMapAttribution(language:widget.language,bright:_mapBright,diagnostic:_mapDiagnostic,
            onRetry:()=>setState((){_mapTileRevision++;_mapDiagnostic=null;_tileFailed=false;}),
            onToggleStyle:()=>setState((){_mapBright=!_mapBright;_mapTileRevision++;_mapDiagnostic=null;_tileFailed=false;})),
          if(_tileFailed)Text(deligoTileError(widget.language)),
          if(p!=null)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.location_on,color:Colors.red),
            title:Text(_address??t('دبوس التسليم','Repère de livraison','Delivery pin')),
            subtitle:Text("${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}"),
            trailing:IconButton(onPressed:_fitPins,tooltip:t('إظهار النقطتين','Afficher les deux points','Show both points'),
              icon:const Icon(Icons.fit_screen))),
        ]else Text(_closedReason,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        const SizedBox(height:12),
        Text(t('قائمة الطعام','Menu','Menu'),style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:12),
        for(final i in _items)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
          FoodPhoto(target:i['id'],version:i['photo_version'],width:70,height:70),
          const SizedBox(width:8),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(i['name'].toString(),style:Theme.of(context).textTheme.titleMedium),
            if(i['description'].toString().isNotEmpty)Text(i['description'].toString()),
            if(i['base_price_dzd'] is num&&(i['base_price_dzd'] as num)>(i['price_dzd'] as num))
              Text("${i['base_price_dzd']} DZD",style:const TextStyle(decoration:TextDecoration.lineThrough,color:Colors.grey)),
            Text("${i['price_dzd']} DZD",style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF075F54))),
            if(i['available']==false)Text(t('نفدت الكمية','Épuisé','Sold out'),style:TextStyle(color:Theme.of(context).colorScheme.error)),
          ])),
          if(_orderAllowed)...[
            IconButton(onPressed:_editable&&(_qty[i['id']]??0)>0?()=>_change(i['id'].toString(),(_qty[i['id']]??0)-1):null,icon:const Icon(Icons.remove_circle_outline)),
            Text("${_qty[i['id']]??0}"),
            IconButton(onPressed:_editable&&i['available']!=false&&(_qty[i['id']]??0)<10&&(_qty.containsKey(i['id'])||_qty.length<20)?()=>_change(i['id'].toString(),(_qty[i['id']]??0)+1):null,icon:const Icon(Icons.add_circle_outline)),
          ],
          ]),
          if(i['available']!=false&&_extras(i).isNotEmpty)...[
            const Divider(),
            Text(t('إضافات اختيارية لكل وحدة من الوجبة','Suppléments par portion','Optional extras per portion')),
            for(final e in _extras(i))CheckboxListTile(dense:true,contentPadding:EdgeInsets.zero,
              value:_selectedExtras[i['id']]?.contains(e['id'])==true,
              title:Text(e['name'].toString()),subtitle:Text("+${e['price_dzd']} DZD"),
              onChanged:_editable&&(_qty[i['id']]??0)>0?(v)=>_toggleExtra(i['id'].toString(),e['id'].toString(),v==true):null),
            if((_qty[i['id']]??0)>0)Text(t('سعر الوحدة مع الإضافات','Prix unitaire avec suppléments','Unit price with extras')+": ${_unit(i)} DZD"),
          ],
        ]))),
        if(_orderAllowed)...[
          const SizedBox(height:12),
          const SizedBox(height:10),
          if(q==null)Text(t('مجموع القائمة المبدئي','Sous-total affiché','Menu subtotal estimate')+": $_estimate DZD"),
          if(q!=null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(t('السعر المؤكد من الخادم','Devis du serveur','Server quote'),style:Theme.of(context).textTheme.titleLarge),
            for(final i in foodList(q['items']))...[
              Text("${i['qty']} × ${i['name']} — ${i['unit_total_dzd']??i['price_dzd']} DZD"),
              for(final e in _chosenExtras(i))Text("  + ${e['name']} · ${e['price_dzd']} DZD "+t('لكل وحدة','par portion','per portion')),
            ],
            if(q['prep_minutes']!=null)Text(t('مدة التحضير المقدرة بعد قبول المطعم','Préparation estimée après acceptation','Estimated prep after acceptance')+": ${q['prep_minutes']} "+t('دقيقة','min','min')),
            if(foodList(q['items']).any((i)=>i['base_price_dzd'] is num&&(i['base_price_dzd'] as num)>(i['price_dzd'] as num)))
              Text(t('تخفيض الوجبات','Économie sur les repas','Food savings')+": ${foodList(q['items']).fold<int>(0,(sum,i)=>sum+((i['base_price_dzd'] as num? ?? i['price_dzd'] as num).toInt()-(i['price_dzd'] as num).toInt())*(i['qty'] as num).toInt())} DZD",style:const TextStyle(color:Color(0xFF075F54))),
            const Divider(),
            Text(t('الوجبات','Repas','Items')+": ${q['subtotal_dzd']} DZD"),
            Text(t('رسوم التوصيل','Frais de livraison','Delivery fee')+": ${q['delivery_dzd']} DZD"),
            Text(t('المسافة','Distance','Distance')+": ${((q['distance_m'] as num)/1000).toStringAsFixed(1)} km"),
            if((q['coupon_discount_dzd'] as num? ??0)>0)
              Text(t('خصم الكوبون','Remise du code','Coupon discount')+": -${q['coupon_discount_dzd']} DZD",style:const TextStyle(color:Color(0xFF075F54),fontWeight:FontWeight.bold)),
            Text("${q['total_dzd']} DZD",style:Theme.of(context).textTheme.headlineSmall),
            if(q['coupon_code']!=null)Text(t('الكوبون المطبق','Code appliqué','Applied coupon')+": ${q['coupon_code']}"),
            if(q['coupons_enabled']==true||q['coupon_code']!=null)...[
              TextField(controller:_couponCode,enabled:!_busy&&!_confirmationUncertain,maxLength:24,textCapitalization:TextCapitalization.characters,textDirection:TextDirection.ltr,
                decoration:InputDecoration(labelText:t('كود التخفيض','Code promotionnel','Coupon code'))),
              Wrap(spacing:8,children:[
                OutlinedButton(onPressed:_busy||_confirmationUncertain?null:()=>_coupon(),child:Text(t('تطبيق الكوبون','Appliquer','Apply coupon'))),
                if(q['coupon_code']!=null)TextButton(onPressed:_busy||_confirmationUncertain?null:()=>_coupon(remove:true),child:Text(t('إزالة الكوبون','Retirer','Remove coupon'))),
              ]),
            ],
            Text(t('صالح لمدة 10 دقائق. لا دفع فعلي.','Valable 10 minutes. Aucun paiement réel.','Valid for 10 minutes. No real payment.')),

            OutlinedButton(onPressed:_busy||_confirmationUncertain?null:()=>setState(_resetQuote),child:Text(t('تعديل السلة أو العنوان','Modifier panier ou adresse','Edit cart or destination'))),
            if(_confirmationUncertain)TextButton(onPressed:_busy?null:_showOrders,child:Text(t('راجع طلباتي','Voir mes commandes','Check my orders'))),
          ]))),

        ],
      ]),
    ));
  }
}
