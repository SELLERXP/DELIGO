import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'admin_api.dart';
import 'deligo_design.dart';

class DriverDirectoryPanel extends StatefulWidget{
  const DriverDirectoryPanel({super.key,required this.language,required this.refreshVersion,
    required this.busy,required this.onApprove,required this.onManage,required this.onApplications});
  final int language;
  final DateTime? refreshVersion;
  final bool busy;
  final VoidCallback onApprove,onApplications;
  final Future<void> Function(AdminAccount) onManage;
  @override State<DriverDirectoryPanel> createState()=>_DriverDirectoryPanelState();
}
class _DriverDirectoryPanelState extends State<DriverDirectoryPanel>{
  final client=Supabase.instance.client;
  final search=TextEditingController();
  late final String? owner;
  String applied='',filter='all';
  int offset=0,total=0,generation=0;
  bool loading=true,failed=false;
  Map<String,dynamic> summary={};
  List<Map<String,dynamic>> rows=[];
  bool get sameOwner=>owner!=null&&client.auth.currentUser?.id==owner;
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  @override void initState(){super.initState();owner=client.auth.currentUser?.id;load();}
  @override void didUpdateWidget(covariant DriverDirectoryPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.refreshVersion!=widget.refreshVersion)load();
  }
  @override void dispose(){generation++;search.dispose();super.dispose();}
  Future<void> load()async{
    if(!mounted||!sameOwner)return;
    final g=++generation;
    setState((){loading=true;failed=false;rows=[];summary={};});
    try{
      final r=await client.rpc('deligo_admin_driver_directory',params:{
        'p_search':applied,'p_filter':filter,'p_offset':offset,
      }).timeout(const Duration(seconds:15));
      if(!mounted||!sameOwner||g!=generation)return;
      if(r is! Map||r['approved']!=true||r['invalid']==true||r['items'] is! List||
        (r['items'] as List).length>20||r['summary'] is! Map||r['total'] is! num){
        throw const FormatException('directory');
      }
      final count=(r['total'] as num).toInt();
      if(offset>0&&count<=offset){
        offset=count==0?0:((count-1)~/20)*20;
        await load();return;
      }
      final items=(r['items'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
      for(final item in items){AdminAccount.fromJson(item,driver:true);}
      setState((){rows=items;summary=Map<String,dynamic>.from(r['summary'] as Map);total=count;});
    }catch(_){if(mounted&&g==generation)setState(()=>failed=true);}
    finally{if(mounted&&g==generation)setState(()=>loading=false);}
  }
  void apply(){applied=search.text.trim();offset=0;load();}
  void select(String state){filter=state;offset=0;load();}
  String label(String state)=>switch(state){
    'available'=>t('متاح','Disponible','Available'),
    'active'=>t('في رحلة','En course','On trip'),
    'offline'=>t('غير متاح','Indisponible','Unavailable'),
    'disabled'=>t('معطل / غير مؤكد','Inactif / non confirmé','Disabled / unconfirmed'),
    _=>t('الكل','Tous','All'),
  };
  Color tone(String state)=>switch(state){
    'available'=>deligoGreen,'active'=>const Color(0xFF946012),
    'disabled'=>const Color(0xFF9C382C),_=>const Color(0xFF52645E),
  };
  String safe(Object? v)=>v==null||v.toString().trim().isEmpty?'—':v.toString();
  Widget metric(String state)=>InkWell(borderRadius:BorderRadius.circular(16),onTap:loading?null:()=>select(state),
    child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:filter==state?const Color(0xFFE1F2E9):Colors.white,
      borderRadius:BorderRadius.circular(16),border:Border.all(color:filter==state?deligoGreen:deligoLine)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text(label(state),style:TextStyle(color:tone(state),fontSize:12,fontWeight:FontWeight.w600)),
        Text(safe(summary[state]),style:const TextStyle(color:deligoInk,fontWeight:FontWeight.w900,fontSize:24)),
      ])));
  Widget info(String name,Object? value)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(
    crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:Text(name)),const SizedBox(width:10),
      Expanded(child:SelectableText(safe(value),style:const TextStyle(fontWeight:FontWeight.w600)))]));
  Widget badge(String state)=>Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
    decoration:BoxDecoration(color:tone(state).withAlpha(22),borderRadius:BorderRadius.circular(30)),
    child:Text(label(state),maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:tone(state),fontWeight:FontWeight.w700,fontSize:12)));
  Widget driverCard(Map<String,dynamic> row){
    final a=AdminAccount.fromJson(row,driver:true);
    final state=row['driver_state'] as String? ?? 'offline';
    final r=row['rating']; final avg=r is Map?r['rating_average']:null,count=r is Map?r['rating_count']:null;
    final hasRating=avg is num&&avg.isFinite&&avg>=1&&avg<=5;
    final name=a.name.trim().isEmpty?t('بدون اسم','Sans nom','Unnamed'):a.name;
    return Card(child:ExpansionTile(
      key:ValueKey(a.id),
      leading:CircleAvatar(backgroundColor:const Color(0xFFE1F2E9),foregroundColor:deligoGreen,
        child:const Icon(Icons.directions_car_rounded)),
      title:Text(name,style:const TextStyle(fontWeight:FontWeight.w800)),
      subtitle:Text(row['vehicle_model']!=null?'${safe(row['vehicle_model'])} · ${safe(row['vehicle_plate'])}':
        t('بيانات السيارة غير مكتملة','Véhicule non renseigné','Vehicle details missing')),
      trailing:ConstrainedBox(constraints:const BoxConstraints(maxWidth:118),child:badge(state)),
      children:[Padding(padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Divider(),
          info('User UID',a.id),
          info(t('البريد المؤكد','E-mail confirmé','Email confirmed'),a.confirmed?t('نعم','Oui','Yes'):t('لا','Non','No')),
          info(t('اللون','Couleur','Color'),row['vehicle_color']),
          info(t('اللوحة','Immatriculation','Plate'),row['vehicle_plate']),
          info(t('رقم التواصل محفوظ','Contact enregistré','Contact saved'),row['contact_saved']==true?t('نعم','Oui','Yes'):t('لا','Non','No')),
          info(t('إشارة موقع حديثة','Position récente','Recent location signal'),row['fresh_location']==true?t('نعم','Oui','Yes'):t('لا','Non','No')),
          info(t('الطلبات المكتملة','Demandes terminées','Completed requests'),row['completed']),
          info(t('التقييم','Note','Rating'),hasRating?'${avg.toStringAsFixed(1)}/5 · ${safe(count)}':t('لا يوجد تقييم','Pas de note','Not rated')),
          const SizedBox(height:8),
          Align(alignment:AlignmentDirectional.centerEnd,child:OutlinedButton.icon(
            style:OutlinedButton.styleFrom(foregroundColor:a.enabled?const Color(0xFF9C382C):deligoGreen),
            onPressed:widget.busy||loading||(a.enabled&&a.active==true)?null:()async{
              await widget.onManage(a);
              if(mounted&&sameOwner)await load();
            },
            icon:Icon(a.enabled?Icons.person_off_outlined:Icons.person_add_alt_1_outlined),
            label:Text(a.enabled?t('تعطيل الحساب','Désactiver','Disable account'):t('إعادة التفعيل','Réactiver','Re-enable')))),
          if(a.enabled&&a.active==true)Text(t('أنه الرحلة قبل تعطيل الحساب.','Terminez la course avant désactivation.','Finish the active trip before disabling.'),
            style:const TextStyle(fontSize:12,color:Color(0xFF946012))),
        ],
      ))],
    ));
  }
  @override Widget build(BuildContext context){
    if(!sameOwner)return const SizedBox.shrink();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        FilledButton.icon(onPressed:widget.busy?null:widget.onApprove,icon:const Icon(Icons.person_add_alt_1_outlined),label:Text(t('اعتماد حساب','Autoriser un compte','Approve account'))),
        OutlinedButton.icon(onPressed:widget.onApplications,icon:const Icon(Icons.assignment_ind_outlined),label:Text(t('طلبات الاعتماد','Candidatures','Applications'))),
        IconButton(tooltip:t('تحديث','Actualiser','Refresh'),onPressed:loading?null:load,icon:const Icon(Icons.refresh)),
      ]),
      const SizedBox(height:14),
      LayoutBuilder(builder:(context,c){
        final cols=c.maxWidth>=750?5:c.maxWidth>=420?3:2;
        final width=(c.maxWidth-(cols-1)*8)/cols;
        return Wrap(spacing:8,runSpacing:8,children:[for(final state in ['all','available','active','offline','disabled'])
          SizedBox(width:width,child:metric(state))]);
      }),
      const SizedBox(height:16),
      TextField(controller:search,maxLength:80,onSubmitted:(_)=>apply(),
        decoration:InputDecoration(counterText:'',hintText:t('بحث بالاسم، المعرّف، السيارة أو اللوحة','Nom, ID, véhicule ou plaque','Name, ID, vehicle or plate'),
          prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:loading?null:apply,tooltip:t('بحث','Rechercher','Search'),icon:const Icon(Icons.arrow_forward)))),
      const SizedBox(height:6),
      Text(t('الحالة من آخر تحديث. التوفر لا يعني بالضرورة اتصال GPS.','État à la dernière actualisation; disponibilité ≠ GPS.','State as of last refresh; availability does not imply GPS.'),
        style:const TextStyle(color:Color(0xFF52645E),fontSize:12)),
      if(loading)const LinearProgressIndicator()
      else if(failed)Text(t('تعذر تأكيد دليل السائقين. أعد التحديث.','Annuaire non confirmé. Actualisez.','Could not verify driver directory. Refresh.'))
      else ...[
        const SizedBox(height:10),
        Text(total==0?t('لا توجد نتائج','Aucun résultat','No matching drivers'):'${offset+1}–${offset+rows.length} / $total',
          style:const TextStyle(fontWeight:FontWeight.w700)),
        for(final row in rows)driverCard(row),
        if(total>20)Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(onPressed:offset==0?null:(){offset-=20;load();},tooltip:t('السابق','Précédent','Previous'),icon:const Icon(Icons.chevron_left)),
          Text('${offset~/20+1} / ${(total+19)~/20}'),
          IconButton(onPressed:offset+20>=total?null:(){offset+=20;load();},tooltip:t('التالي','Suivant','Next'),icon:const Icon(Icons.chevron_right)),
        ]),
      ],
    ]);
  }
}
