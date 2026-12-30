import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Only approved/authorized photo versions are fetched. No public URL or embedded credentials.
class FoodPhoto extends StatefulWidget{
  const FoodPhoto({super.key,required this.target,required this.version,this.width=100,this.height=84,this.icon=Icons.restaurant_outlined});
  final Object? target,version;
  final double width,height;
  final IconData icon;
  @override State<FoodPhoto> createState()=>_FoodPhotoState();
}
class _FoodPhotoState extends State<FoodPhoto>{
  Future<Uint8List?>? _pending;
  @override void initState(){super.initState();_start();}
  @override void didUpdateWidget(covariant FoodPhoto old){
    super.didUpdateWidget(old);
    if(old.target!=widget.target||old.version!=widget.version)_start();
  }
  void _start(){_pending=widget.version is String&&widget.target is String?_load(widget.target as String,widget.version as String):null;}
  Future<Uint8List?> _load(String target,String version)async{
    try{
      final data=await Supabase.instance.client.rpc('deligo_food_photo',params:{'p_target':target,'p_version':version}).timeout(const Duration(seconds:12));
      if(data is! Map||data['result']!='ok'||data['png'] is! String)return null;
      final encoded=data['png'] as String;
      if(encoded.length>307000)return null;
      final png=base64Decode(encoded);
      if(png.length<33||png.length>230000)return null;
      return png;
    }catch(_){return null;}
  }
  Widget _fallback()=>ColoredBox(color:const Color(0xFFE5F1ED),child:Center(child:Icon(widget.icon,color:const Color(0xFF075F54),size:30)));
  @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(12),child:SizedBox(width:widget.width,height:widget.height,
    child:_pending==null?_fallback():FutureBuilder<Uint8List?>(key:ValueKey(widget.version),future:_pending,builder:(_,s){
      final png=s.data;
      if(png==null)return _fallback();
      return Image.memory(png,fit:BoxFit.cover,cacheWidth:256,errorBuilder:(_,__,___)=>_fallback());
    }),
  ));
}
String foodCategoryLabel(Map<String,dynamic> c,int language)=>c[language==1?'name_fr':language==2?'name_en':'name_ar']?.toString()??'';
