import 'package:flutter/material.dart';
import 'deligo_design.dart';

class DeligoAdminNavItem {
  const DeligoAdminNavItem({required this.id,required this.label,required this.icon,required this.selected,required this.onTap});
  final String id,label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
}

class DeligoAdminNavigation extends StatefulWidget {
  const DeligoAdminNavigation({super.key,required this.language,required this.items});
  final int language;
  final List<DeligoAdminNavItem> items;
  @override State<DeligoAdminNavigation> createState()=>_DeligoAdminNavigationState();
}
class _DeligoAdminNavigationState extends State<DeligoAdminNavigation>{
  final _scroll=ScrollController(),_search=TextEditingController();
  String _query='';
  String t(String a,String f,String e)=>widget.language==0?a:widget.language==1?f:e;
  @override void dispose(){_scroll.dispose();_search.dispose();super.dispose();}
  void _filter(String s){setState(()=>_query=s.trim().toLowerCase());if(_scroll.hasClients)_scroll.jumpTo(0);}
  Widget _tile(DeligoAdminNavItem item)=>Padding(padding:const EdgeInsets.symmetric(vertical:2),child:Material(
    color:item.selected?deligoEmerald:Colors.transparent,borderRadius:BorderRadius.circular(10),
    child:ListTile(
      onTap:item.onTap,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)),
      minTileHeight:48,contentPadding:const EdgeInsetsDirectional.fromSTEB(10,0,8,0),horizontalTitleGap:10,
      leading:Icon(item.icon,size:21,color:item.selected?deligoMidnight:const Color(0xFFC7D4DE)),
      title:Text(item.label,style:TextStyle(fontSize:13,fontWeight:item.selected?FontWeight.w800:FontWeight.w500,color:item.selected?deligoMidnight:Colors.white),maxLines:2,overflow:TextOverflow.ellipsis),
      selected:item.selected,selectedColor:deligoMidnight,
    ),
  ));
  @override Widget build(BuildContext context){
    final sections=<({String title,List<String> ids})>[
      (title:'',ids:['overview','platform']),
      (title:t('الخدمات','Services','Services'),ids:['partners','special','fleet','release']),
      (title:t('التشغيل','Opérations','Operations'),ids:['rides','parcels','foodOrders','dispatch']),
      (title:t('الحسابات','Comptes','Accounts'),ids:['riders','drivers','applications']),
      (title:t('المالية','Finances','Finance'),ids:['pricing','parcelPricing','finance']),
      (title:t('الإدارة','Administration','Administration'),ids:['support','audit']),
    ];
    final items=widget.items.where((i)=>i.label.toLowerCase().contains(_query)||i.id.toLowerCase().contains(_query)).toList();
    final known=sections.expand((s)=>s.ids).toSet();
    return Container(width:244,color:deligoMidnight,child:SafeArea(child:Padding(
      padding:const EdgeInsets.fromLTRB(12,16,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Padding(padding:EdgeInsetsDirectional.fromSTEB(7,4,7,15),child:Row(children:[
          DeligoMark(size:38,onDark:true),SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Deligo',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w800)),
            Text('Admin',style:TextStyle(color:Color(0xFFB9C7D6),fontSize:12)),
          ]))
        ])),
        TextField(controller:_search,onChanged:_filter,style:const TextStyle(color:Colors.white,fontSize:13),
          decoration:InputDecoration(isDense:true,filled:true,fillColor:const Color(0xFF18243A),
            hintText:t('ابحث في الأقسام','Rechercher','Find a section'),hintStyle:const TextStyle(color:Color(0xFFC7D4DE),fontSize:12),
            prefixIcon:const Icon(Icons.search,color:Color(0xFFC7D4DE),size:18),
            suffixIcon:_query.isEmpty?null:IconButton(onPressed:(){_search.clear();_filter('');},icon:const Icon(Icons.close,color:Colors.white,size:16)),
            border:OutlineInputBorder(borderRadius:BorderRadius.circular(10),borderSide:BorderSide.none))),
        const SizedBox(height:12),
        Expanded(child:ScrollbarTheme(data:const ScrollbarThemeData(thumbColor:WidgetStatePropertyAll(Color(0xFF83C8B4)),trackColor:WidgetStatePropertyAll(Color(0xFF18243A))),
          child:Scrollbar(controller:_scroll,thumbVisibility:true,interactive:true,thickness:7,radius:const Radius.circular(5),
            child:ScrollConfiguration(behavior:ScrollConfiguration.of(context).copyWith(scrollbars:false),
              child:ListView(controller:_scroll,primary:false,padding:const EdgeInsetsDirectional.only(end:10),children:[
                for(final section in sections)if(items.any((i)=>section.ids.contains(i.id)))...[
                  if(section.title.isNotEmpty)Padding(padding:const EdgeInsetsDirectional.fromSTEB(10,14,4,4),child:Text(section.title,style:const TextStyle(color:Color(0xFFB9C7D6),fontSize:11,fontWeight:FontWeight.w600))),
                  for(final id in section.ids)for(final item in items.where((i)=>i.id==id))_tile(item),
                ],
                for(final item in items.where((i)=>!known.contains(i.id)))_tile(item),
                if(items.isEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(t('لا توجد نتائج','Aucun résultat','No results'),style:const TextStyle(color:Colors.white70))),
              ]))))),
        const Divider(color:Color(0xFF344054)),
        Padding(padding:const EdgeInsets.all(8),child:Row(children:[
          const Icon(Icons.verified_user_outlined,color:deligoEmerald,size:18),const SizedBox(width:8),
          Expanded(child:Text(t('مدير تجريبي','Admin test','Test admin'),style:const TextStyle(color:Color(0xFFC7D4DE),fontSize:12))),
        ])),
      ]),
    )));
  }
}
