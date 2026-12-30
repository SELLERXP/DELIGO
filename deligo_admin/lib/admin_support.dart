import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support_center.dart';

class AdminSupportPanel extends StatefulWidget {
  const AdminSupportPanel({super.key,required this.language});
  final int language;
  @override State<AdminSupportPanel> createState()=>_AdminSupportPanelState();
}
class _AdminSupportPanelState extends State<AdminSupportPanel>{
  final client=Supabase.instance.client;
  late final String? owner=client.auth.currentUser?.id;
  List<Map<String,dynamic>> rows=[];
  bool loading=true,error=false;
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  bool get allowed=>owner!=null&&owner==client.auth.currentUser?.id;
  @override void initState(){super.initState();refresh();}
  Future<void> refresh()async{
    if(!mounted||!allowed)return;
    setState((){loading=true;error=false;rows=[];});
    try{
      final v=await client.rpc('deligo_admin_support_list').timeout(const Duration(seconds:12));
      if(!mounted||!allowed)return;
      if(v is! Map||v['approved']!=true||v['tickets'] is! List)throw const FormatException('support');
      setState(()=>rows=(v['tickets'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList());
    }catch(_){if(mounted)setState(()=>error=true);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> edit(Map<String,dynamic> row)async{
    if(!allowed||loading)return;
    final changed=await showDialog<bool>(context:context,builder:(_)=>_TicketEditor(
      row:row,language:widget.language,owner:owner!));
    if(mounted&&changed==true)await refresh();
  }
  @override Widget build(BuildContext context){
    if(!allowed)return const SizedBox.shrink();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(t('طلبات الدعم','Demandes de support','Support tickets'),style:Theme.of(context).textTheme.titleLarge)),
        IconButton(onPressed:loading?null:refresh,icon:const Icon(Icons.refresh))]),
      Text(t('دعم تجريبي غير فوري. أحدث 80 تذكرة، المفتوحة أولًا.','Support de test non instantané. 80 tickets, ouverts en priorité.','Non-instant test support. Latest 80 tickets, open first.')),
      if(loading)const LinearProgressIndicator()
      else if(error)Text(t('تعذر تأكيد البيانات','Données indisponibles','Could not verify data'))
      else if(rows.isEmpty)Text(t('لا توجد تذاكر','Aucun ticket','No tickets'))
      else for(final r in rows)Card(child:ExpansionTile(
        title:Text('${supportCategory(r['category'] as String?,widget.language)} — ${supportStatus(r['status'] as String?,widget.language)}'),
        subtitle:Text('${r['owner_name']??'—'} · ${r['owner_role']=='driver'?t('سائق','Chauffeur','Driver'):t('زبون','Passager','Rider')} · ${supportDate(r['created_at'])}'),
        children:[Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          SelectableText(r['body']?.toString()??'—'),
          if(r['ride_id']!=null)SelectableText('${t('الرحلة','Course','Ride')}: ${r['ride_id']}'),
          if(r['reply']!=null)Text('${t('الرد','Réponse','Reply')}: ${r['reply']}'),
          OutlinedButton.icon(onPressed:()=>edit(r),icon:const Icon(Icons.edit_outlined),label:Text(t('معالجة التذكرة','Traiter','Review ticket'))),
        ]))],
      )),
    ]);
  }
}
class _TicketEditor extends StatefulWidget{
  const _TicketEditor({required this.row,required this.language,required this.owner});
  final Map<String,dynamic> row;final int language;final String owner;
  @override State<_TicketEditor> createState()=>_TicketEditorState();
}
class _TicketEditorState extends State<_TicketEditor>{
  late String status=widget.row['status'] as String;
  late final TextEditingController reply=TextEditingController(text:widget.row['reply']?.toString()??'');
  bool busy=false;String? error;
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  @override void dispose(){reply.dispose();super.dispose();}
  Future<void> save()async{
    if(busy)return;
    if(status=='resolved'&&reply.text.trim().isEmpty){setState(()=>error=t('أدخل ردًا لإغلاق التذكرة','Réponse obligatoire','Reply required'));return;}
    final client=Supabase.instance.client;
    if(client.auth.currentUser?.id!=widget.owner)return;
    setState((){busy=true;error=null;});
    try{
      final v=await client.rpc('deligo_admin_support_update',params:{'p_id':widget.row['id'],'p_revision':widget.row['revision'],'p_status':status,'p_reply':reply.text.trim()}).timeout(const Duration(seconds:12));
      if(!mounted)return;
      if(v=='updated'||v=='version_changed'){
        if(v=='version_changed')ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(t('تم تعديل التذكرة، أعد المراجعة.','Ticket modifié, veuillez le relire.','Ticket changed; review again.'))));
        Navigator.pop(context,true);return;
      }
      setState(()=>error=t('تعذر الحفظ','Enregistrement non confirmé','Save not confirmed'));
    }catch(_){if(mounted)setState(()=>error=t('تحقق من الاتصال ثم حدّث القائمة','Vérifiez la connexion et actualisez','Check connection and refresh'));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(t('رد الإدارة','Réponse admin','Admin reply')),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:status,items:['open','in_review','resolved'].map((s)=>DropdownMenuItem(value:s,child:Text(supportStatus(s,widget.language)))).toList(),onChanged:busy?null:(s){if(s!=null)setState(()=>status=s);}),
      TextField(controller:reply,enabled:!busy,maxLength:600,maxLines:4,decoration:InputDecoration(labelText:t('الرد','Réponse','Reply'))),
      if(error!=null)Text(error!),
    ])),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:Text(t('إغلاق','Fermer','Close'))),
      FilledButton(onPressed:busy?null:save,child:Text(t('حفظ','Enregistrer','Save')))]);
}
