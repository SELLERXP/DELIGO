import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String releaseText(int l,String ar,String fr,String en)=>[ar,fr,en][l.clamp(0,2).toInt()];
Map<String,dynamic> releaseMap(dynamic v)=>v is Map?Map<String,dynamic>.from(v):<String,dynamic>{};
List<Map<String,dynamic>> releaseRows(dynamic v)=>v is List?v.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():[];
Future<dynamic> releaseRpc(String name,[Map<String,dynamic>? params])=>Supabase.instance.client.rpc(name,params:params).timeout(const Duration(seconds:25));
String releaseUuid(){
 final random=Random.secure();final b=List<int>.generate(16,(_)=>random.nextInt(256));
 b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
 final s=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
 return '${s.substring(0,8)}-${s.substring(8,12)}-${s.substring(12,16)}-${s.substring(16,20)}-${s.substring(20)}';
}
String releaseError(int l,dynamic result){
 switch(result){
 case 'version_changed':return releaseText(l,'تغيّرت البيانات، حدّث الصفحة وأعد المحاولة.','Données modifiées. Actualisez.','Data changed. Refresh and retry.');
 case 'driver_unavailable':return releaseText(l,'السائق غير متاح.','Chauffeur indisponible.','Driver unavailable.');
 case 'quote_expired':return releaseText(l,'انتهت صلاحية العرض.','Devis expiré.','Quote expired.');
 case 'limit_reached':return releaseText(l,'بلغت الحد المسموح.','Limite atteinte.','Limit reached.');
 case 'too_early':return releaseText(l,'لم يحن موعد الخدمة.','Trop tôt pour commencer.','Too early to start.');
 case 'invalid_values':return releaseText(l,'تحقق من البيانات المدخلة.','Vérifiez les données.','Check the entered data.');
 case 'disabled':return releaseText(l,'الخدمة معطّلة.','Service désactivé.','Service disabled.');
 default:return releaseText(l,'لم يتم تأكيد العملية. تحقق من الصلاحيات والاتصال.','Action non confirmée. Vérifiez les droits et la connexion.','Action not confirmed. Check access and connection.');
 }
}
void releaseNotice(BuildContext c,String message)=>ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text(message)));
class ReleaseAnnouncement extends StatefulWidget{
 const ReleaseAnnouncement({super.key,required this.language});final int language;
 @override State<ReleaseAnnouncement> createState()=>_ReleaseAnnouncementState();
}
class _ReleaseAnnouncementState extends State<ReleaseAnnouncement>{
 late final Future<dynamic> _flags=releaseRpc('deligo_release_public');
 @override Widget build(BuildContext context)=>FutureBuilder<dynamic>(future:_flags,builder:(c,s){
 final text=releaseMap(s.data)['announcement_${['ar','fr','en'][widget.language]}']?.toString().trim()??'';
 return text.isEmpty?const SizedBox.shrink():Card(child:ListTile(leading:const Icon(Icons.campaign_outlined),title:Text(text)));
 });
}
