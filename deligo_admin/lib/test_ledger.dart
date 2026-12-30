import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support_center.dart';

class TestLedgerButton extends StatelessWidget{
  const TestLedgerButton({super.key,required this.language});
  final int language;
  @override Widget build(BuildContext context)=>OutlinedButton.icon(
    icon:const Icon(Icons.account_balance_wallet_outlined),
    label:Text(['أرباحي التجريبية','Mes gains estimés','My estimated earnings'][language]),
    onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Directionality(
      textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
      child:Scaffold(appBar:AppBar(title:Text(['سجل الأرباح','Historique des gains','Earnings history'][language])),
        body:SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(16),
          child:TestLedgerPanel(language:language,admin:false))))))),
  );
}
class TestLedgerPanel extends StatefulWidget{
  const TestLedgerPanel({super.key,required this.language,required this.admin});
  final int language;final bool admin;
  @override State<TestLedgerPanel> createState()=>_TestLedgerPanelState();
}
class _TestLedgerPanelState extends State<TestLedgerPanel>{
  int _days=7,_generation=0;bool _loading=true,_error=false;
  Map<String,dynamic>? _data;
  String? _owner;
  String t(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override void initState(){super.initState();_owner=Supabase.instance.client.auth.currentUser?.id;_load();}
  @override void dispose(){_generation++;super.dispose();}
  Future<void> _load()async{
    final g=++_generation;
    if(mounted)setState((){_loading=true;_error=false;_data=null;});
    try{
      final client=Supabase.instance.client;
      if(_owner==null||client.auth.currentUser?.id!=_owner)throw const FormatException('owner');
      final value=await client.rpc(widget.admin?'deligo_admin_test_finance':'deligo_driver_test_earnings',params:{'p_days':_days})
        .timeout(const Duration(seconds:12));
      if(!mounted||g!=_generation||client.auth.currentUser?.id!=_owner)return;
      if(value is! Map||value['approved']!=true)throw const FormatException('ledger');
      setState(()=>_data=Map<String,dynamic>.from(value));
    }catch(_){if(mounted&&g==_generation)setState(()=>_error=true);}
    finally{if(mounted&&g==_generation)setState(()=>_loading=false);}
  }
  String _v(Object? x)=>x is num&&x.isFinite?x.toStringAsFixed(0):'—';
  Widget _metric(String label,Object? value,{bool money=true})=>Container(
    constraints:const BoxConstraints(minWidth:140),padding:const EdgeInsets.all(14),
    decoration:BoxDecoration(color:const Color(0xFFE6F3EC),borderRadius:BorderRadius.circular(14)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(fontSize:12,color:Color(0xFF34534A))),
      Text('${_v(value)}${money?' DZD':''}',textDirection:TextDirection.ltr,
        style:const TextStyle(fontWeight:FontWeight.w900,fontSize:20,color:Color(0xFF075F54))),
    ]),
  );
  @override Widget build(BuildContext context){
    if(_owner==null||_owner!=Supabase.instance.client.auth.currentUser?.id)return const SizedBox.shrink();
    final d=_data;
    final rows=d?[widget.admin?'drivers':'rows'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text(t('آخر الأيام','Période récente','Recent period'))),
        DropdownButton<int>(value:_days,onChanged:_loading?null:(n){if(n!=null){setState(()=>_days=n);_load();}},
          items:[for(final n in [1,7,30,90])DropdownMenuItem(value:n,child:Text('$n ${t("يوم","j","days")}'))]),
        IconButton(onPressed:_loading?null:_load,icon:const Icon(Icons.refresh)),
      ]),
      Text(t('تقديرات الرحلات المكتملة فقط. ليست رصيدًا أو أموالًا مدفوعة.',
        'Estimations des courses terminées uniquement, aucun solde réel.',
        'Completed-trip estimates only, not a balance or actual payment.')),
      if(_loading)const LinearProgressIndicator(),
      if(_error)Text(t('البيانات غير متاحة.','Données indisponibles.','Data unavailable.')),
      if(d!=null)...[
        const SizedBox(height:10),
        Wrap(spacing:8,runSpacing:8,children:[
          _metric(t('مجموع الأسعار','Tarifs','Fares'),d['fare']),
          _metric(t('حصة السائقين','Part chauffeurs','Driver share'),d['net']),
          _metric(t('عمولة تقديرية','Commission','Estimated commission'),d['commission']),
          _metric(t('مكتملة','Terminées','Completed'),d['count'],money:false),
        ]),
        Text(t('ذات التعريفة المحفوظة: ${_v(d["priced_count"])} من ${_v(d["count"])}',
          'Avec tarif enregistré : ${_v(d["priced_count"])} sur ${_v(d["count"])}',
          'With stored split: ${_v(d["priced_count"])} of ${_v(d["count"])}'),style:const TextStyle(fontSize:12)),
        if(widget.admin)...[
          const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[
            _metric(t('شكاوى مفتوحة','Ouvertes','Open tickets'),d['open_tickets'],money:false),
            _metric(t('قيد المراجعة','En cours','In review'),d['review_tickets'],money:false),
            _metric(t('محلولة','Résolues','Resolved'),d['resolved_tickets'],money:false),
          ]),
        ],
        const SizedBox(height:14),Text(widget.admin?t('أعلى 50 سائقًا حسب الحصة التقديرية','50 chauffeurs par part estimée','Top 50 drivers by estimated share'):
          t('آخر 50 طلبًا في الفترة','50 dernières demandes','Last 50 requests in period'),style:const TextStyle(fontWeight:FontWeight.w800)),
        if(rows is List)for(final item in rows)if(item is Map)Card(child:ListTile(
          leading:Icon(widget.admin?Icons.person_outline:Icons.route_outlined),
          title:Text(widget.admin?item['name']?.toString()??'—':item['service_kind']=='food'?t('طعام','Repas','Food'):item['service_kind']=='parcel'?t('طرد','Colis','Parcel'):t('رحلة','Course','Trip')),
          subtitle:Text(widget.admin?t('${_v(item["count"])} مكتملة','${_v(item["count"])} terminées','${_v(item["count"])} completed'):supportDate(item['completed_at'])),
          trailing:Text(item[widget.admin?'net':'driver_net_dzd']==null?'—':'${_v(item[widget.admin?'net':'driver_net_dzd'])} DZD',
            style:const TextStyle(fontWeight:FontWeight.w800,color:Color(0xFF075F54))),
        )),
      ],
    ]);
  }
}
