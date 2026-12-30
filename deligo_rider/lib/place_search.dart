import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'address_service.dart';

class PlaceSearch extends StatefulWidget {
  const PlaceSearch({super.key,required this.apiKey,required this.language,
    required this.enabled,required this.target,required this.targetLabel,
    required this.onSelected,this.bias,this.activePoint,this.activeLabel,this.owner,this.compact=false,this.afterFavorites});
  final String apiKey,targetLabel;
  final int language,target;
  final bool enabled,compact;
  final Widget? afterFavorites;
  final LatLng? bias,activePoint;
  final String? activeLabel,owner;
  final void Function(PlaceResult) onSelected;
  @override State<PlaceSearch> createState()=>_PlaceSearchState();
}
class _PlaceSearchState extends State<PlaceSearch> with WidgetsBindingObserver {
  final _text=TextEditingController();
  final _focus=FocusNode();
  final _cache=<String,List<PlaceResult>>{};
  final _favorites=<String,PlaceResult>{};
  Timer? _timer;
  int _generation=0,_ownerGeneration=0;
  bool _loading=false,_searched=false,_favoritesBusy=false,_citiesOnly=false;
  AddressIssue? _issue;
  List<PlaceResult> _options=[];
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  String? get _favoriteKey=>widget.owner==null?null:'deligo_local_places_v1_${widget.owner}';
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);unawaited(_loadFavorites());
  }
  @override void didUpdateWidget(covariant PlaceSearch old){
    super.didUpdateWidget(old);
    if(old.target!=widget.target||old.language!=widget.language||old.apiKey!=widget.apiKey||
      (old.enabled&&!widget.enabled)||old.owner!=widget.owner||
      old.activePoint!=widget.activePoint){
      _resetSearch(clearText:true);
    }
    if(old.apiKey!=widget.apiKey||old.owner!=widget.owner)_cache.clear();
    if(old.owner!=widget.owner){
      _ownerGeneration++;_favorites.clear();_favoritesBusy=false;unawaited(_loadFavorites());
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused||state==AppLifecycleState.hidden||state==AppLifecycleState.detached){
      _timer?.cancel();_generation++;
      if(mounted)setState((){_loading=false;_options=[];_searched=false;});
    }
  }
  void _resetSearch({bool clearText=false}){
    _timer?.cancel();_generation++;_options=[];_issue=null;_loading=false;_searched=false;
    if(clearText)_text.clear();
  }
  @override void dispose(){
    _generation++;_ownerGeneration++;_timer?.cancel();WidgetsBinding.instance.removeObserver(this);
    _text.dispose();_focus.dispose();super.dispose();
  }
  void _changed(String value,{bool immediate=false}){
    _timer?.cancel();final generation=++_generation;
    final q=value.trim();
    setState((){_options=[];_loading=false;_issue=null;_searched=false;});
    if(!widget.enabled||q.runes.length<(_citiesOnly?2:3)||q.runes.length>100)return;
    if(immediate){unawaited(_search(q,generation,submitted:true));}
    else {_timer=Timer(const Duration(milliseconds:700),()=>unawaited(_search(q,generation)));}
  }
  bool _live(int generation)=>mounted&&widget.enabled&&generation==_generation;
  Future<void> _search(String q,int generation,{bool submitted=false})async{
    if(!_live(generation))return;
    final bias=widget.bias;
    final k='${widget.language}|$_citiesOnly|$submitted|${bias?.latitude.toStringAsFixed(2)}|${bias?.longitude.toStringAsFixed(2)}|${q.toLowerCase()}';
    final cached=_cache[k];
    setState((){_loading=cached==null;_issue=null;_searched=false;});
    try{
      final results=cached??await GeoapifyAddressService(apiKey:widget.apiKey).search(q,widget.language,bias:bias,citiesOnly:_citiesOnly,submitted:submitted);
      if(!_live(generation))return;
      if(cached==null){if(_cache.length>=24)_cache.remove(_cache.keys.first);_cache[k]=results;}
      setState((){_options=results;_searched=true;});
    }on AddressFailure catch(e){if(_live(generation))setState(()=>_issue=e.issue);}
    catch(_){if(_live(generation))setState(()=>_issue=AddressIssue.connection);}
    finally{if(_live(generation))setState(()=>_loading=false);}
  }
  void _select(PlaceResult p){
    if(!widget.enabled)return;
    _focus.unfocus();
    setState(()=>_resetSearch(clearText:true));
    widget.onSelected(p);
  }
  String _error(AddressIssue issue)=>switch(issue){
    AddressIssue.invalidKey=>tr('مفتاح الخرائط لا يسمح بالبحث.','Clé non autorisée pour la recherche.','Map key not authorized for search.'),
    AddressIssue.quota=>tr('تم بلوغ حد خدمة البحث. استخدم الخريطة أو حاول لاحقًا.','Limite de recherche atteinte. Utilisez la carte ou réessayez.','Search quota reached. Use the map or retry later.'),
    _=>tr('تعذر البحث. يمكنك تحديد النقطة على الخريطة.','Recherche indisponible. Choisissez sur la carte.','Search unavailable. Select on the map.'),
  };
  Future<void> _loadFavorites()async{
    final key=_favoriteKey,g=_ownerGeneration;
    if(key==null)return;
    try{
      final prefs=await SharedPreferences.getInstance();
      if(!mounted||g!=_ownerGeneration||key!=_favoriteKey)return;
      final raw=jsonDecode(prefs.getString(key)??'{}');
      if(raw is! Map)return;
      setState((){
        _favorites.clear();
        for(final slot in ['home','work']){
          final p=PlaceResult.parse(raw[slot],requireCountry:false);
          if(p!=null)_favorites[slot]=p;
        }
      });
    }catch(_){/* corrupt/absent local preference; don't log addresses */}
  }
  String _slotName(String slot)=>slot=='home'?tr('المنزل','Domicile','Home'):tr('العمل','Travail','Work');
  Future<void> _writeFavorites(Map<String,PlaceResult> next,int generation,String key)async{
    if(!mounted||_favoritesBusy||generation!=_ownerGeneration||key!=_favoriteKey)return;
    setState(()=>_favoritesBusy=true);
    try{
      final prefs=await SharedPreferences.getInstance();
      if(!mounted||generation!=_ownerGeneration||key!=_favoriteKey)return;
      final ok=next.isEmpty?await prefs.remove(key):await prefs.setString(key,jsonEncode(
        {for(final item in next.entries)item.key:item.value.toLocalJson()},
      ));
      if(!ok)throw StateError('local_save_failed');
      if(mounted&&generation==_ownerGeneration&&key==_favoriteKey){
        setState((){_favorites.clear();_favorites.addAll(next);});
      }
    }catch(_){
      if(mounted&&generation==_ownerGeneration)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text(tr('تعذر حفظ المكان على الجهاز.','Enregistrement local impossible.','Could not save place locally.'))));
    }finally{if(mounted&&generation==_ownerGeneration)setState(()=>_favoritesBusy=false);}
  }
  Future<void> _save(String slot)async{
    final point=widget.activePoint,key=_favoriteKey,g=_ownerGeneration;
    if(!widget.enabled||_favoritesBusy||point==null||key==null||!PlaceResult.validPoint(point))return;
    final label=PlaceResult.cleanLabel(widget.activeLabel);
    final place=PlaceResult(point,label.isNotEmpty?label:
      '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(tr('حفظ ${_slotName(slot)}؟','Enregistrer ${_slotName(slot)} ?','Save ${_slotName(slot)}?')),
      content:Text('${place.label}\n\n'+tr(
        'سيُحفظ هذا المكان اختياريًا في ذاكرة هذا الجهاز للحساب الحالي فقط، وليس في الخادم. يمكنك حذفه في أي وقت.',
        'Ce lieu est conservé sur cet appareil pour ce compte, pas sur le serveur. Suppression possible à tout moment.',
        'This place is stored locally for this account, not on the server. You can delete it at any time.')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(tr('إلغاء','Annuler','Cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr('حفظ','Enregistrer','Save'))),
      ],
    ));
    if(!mounted||ok!=true||g!=_ownerGeneration||key!=_favoriteKey)return;
    await _writeFavorites({..._favorites,slot:place},g,key);
  }
  Future<void> _delete(String slot)async{
    final key=_favoriteKey;
    if(key==null||_favoritesBusy)return;
    final next={..._favorites}..remove(slot);
    await _writeFavorites(next,_ownerGeneration,key);
  }
  Widget _favoriteRow(String slot,IconData icon){
    final p=_favorites[slot];
    return Row(children:[
      Icon(icon,color:const Color(0xFF075F54)),const SizedBox(width:8),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(_slotName(slot),style:const TextStyle(fontWeight:FontWeight.w700)),
        if(p!=null)Text(p.label,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
      ])),
      if(p!=null)IconButton(
        tooltip:tr('استخدم المكان','Utiliser le lieu','Use place'),
        onPressed:widget.enabled?()=>_select(p):null,icon:const Icon(Icons.add_location_alt_outlined)),
      IconButton(tooltip:tr('حفظ النقطة المختارة هنا','Enregistrer le point choisi','Save selected point here'),
        onPressed:widget.enabled&&!_favoritesBusy&&widget.activePoint!=null?()=>_save(slot):null,
        icon:const Icon(Icons.bookmark_add_outlined)),
      if(p!=null)IconButton(tooltip:tr('حذف المكان','Supprimer le lieu','Delete place'),
        onPressed:_favoritesBusy?null:()=>_delete(slot),icon:const Icon(Icons.delete_outline)),
    ]);
  }
  Widget _quickFavorite(String slot,IconData icon) {
    final place=_favorites[slot];
    return Expanded(child:FilledButton.tonalIcon(
      style:FilledButton.styleFrom(backgroundColor:const Color(0xFFEEF2F6),foregroundColor:const Color(0xFF101828),
        padding:const EdgeInsets.symmetric(horizontal:8),minimumSize:const Size(0,48)),
      onPressed:!widget.enabled||_favoritesBusy?null:() {
        if(place!=null){_select(place);}
        else if(widget.activePoint!=null){unawaited(_save(slot));}
        else {ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr(
          'اختر عنوانًا أولًا لحفظه هنا.','Choisissez une adresse à enregistrer.','Choose an address to save here.'))));}
      },
      icon:Icon(icon,size:20),label:Text(_slotName(slot),maxLines:1,overflow:TextOverflow.ellipsis),
    ));
  }
  @override Widget build(BuildContext context) {
    final filters = Wrap(spacing:8,children:[
        ChoiceChip(label:Text(tr('كل الأماكن','Tous les lieux','All places')),selected:!_citiesOnly,
          onSelected:widget.enabled?(_){setState(()=>_citiesOnly=false);_changed(_text.text);}:null),
        ChoiceChip(label:Text(tr('مدن','Villes','Cities')),selected:_citiesOnly,
          onSelected:widget.enabled?(_){setState(()=>_citiesOnly=true);_changed(_text.text);}:null),
      ]);
    return Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!widget.compact) filters,
      TextField(
        key:ValueKey('address-search-${widget.target}'),
        controller:_text,focusNode:_focus,enabled:widget.enabled,
        maxLength:100,textInputAction:TextInputAction.search,
        onChanged:(v)=>_changed(v),onSubmitted:(v)=>_changed(v,immediate:true),
        decoration:InputDecoration(
          filled:true,fillColor:widget.compact?const Color(0xFFD5F8ED):null,
          labelText:tr('ابحث عن ${widget.targetLabel}',
          'Rechercher : ${widget.targetLabel}','Search: ${widget.targetLabel}'),
          hintText:tr('مدينة، حي، شارع أو معلم في الجزائر','Ville, quartier, rue en Algérie','City, district or street in Algeria'),
          counterText:'',prefixIcon:const Icon(Icons.search),border:const OutlineInputBorder(),
          suffixIcon:IconButton(tooltip:tr('مسح البحث','Effacer','Clear'),
            onPressed:widget.enabled?()=>setState(()=>_resetSearch(clearText:true)):null,icon:const Icon(Icons.close))),
      ),
      if(_citiesOnly)Padding(padding:const EdgeInsets.only(top:6),
        child:Text(tr('اختر المدينة ثم عدّل النقطة على الخريطة لتحديد العنوان بدقة.',
          'Choisissez la ville puis affinez le point sur la carte.',
          'Choose a city, then refine the exact point on the map.'),style:const TextStyle(fontSize:12))),
      if(_loading)const LinearProgressIndicator(),
      if(_issue!=null)Padding(padding:const EdgeInsets.only(top:8),
        child:Text(_error(_issue!),style:const TextStyle(color:Color(0xFF9C382C)))),
      if(_searched&&_options.isEmpty)Padding(padding:const EdgeInsets.only(top:8),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tr('لا توجد اقتراحات. جرّب البحث الكامل أو اسمًا آخر.',
            'Aucune suggestion. Essayez la recherche complète ou un autre nom.','No suggestions. Try full search or another name.')),
          TextButton(onPressed:widget.enabled?()=>_changed(_text.text,immediate:true):null,
            child:Text(tr('بحث كامل','Recherche complète','Full search'))),
        ])),
      for(final p in _options)
        ListTile(dense:true,contentPadding:EdgeInsets.zero,
          leading:const Icon(Icons.location_on_outlined),title:Text(p.label,maxLines:2,overflow:TextOverflow.ellipsis),
          onTap:widget.enabled?()=>_select(p):null),
      if(_options.isNotEmpty)Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:[
        TextButton(onPressed:()=>launchUrl(Uri.parse('https://www.geoapify.com/')),child:const Text('Geoapify')),
        TextButton(onPressed:()=>launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),child:const Text('OpenStreetMap')),
      ]),
      if(widget.compact) ...[
        if(_favoriteKey!=null) ...[
          const SizedBox(height:8),
          Row(children:[_quickFavorite('home',Icons.home_outlined),const SizedBox(width:8),_quickFavorite('work',Icons.work_outline)]),
        ],
        if(widget.afterFavorites!=null)widget.afterFavorites!,
        filters,
      ],
      if(_favoriteKey!=null)
        ExpansionTile(
          tilePadding:EdgeInsets.zero,
          title:Text(tr('المنزل والعمل','Domicile et travail','Home and work')),
          leading:const Icon(Icons.bookmarks_outlined),
          children:[_favoriteRow('home',Icons.home_outlined),_favoriteRow('work',Icons.work_outline)],
        ),
    ]);
  }
}
