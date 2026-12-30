import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _green=Color(0xFF075F54);
const _red=Color(0xFF9C382C);
const _muted=Color(0xFF52645E);

int _number(Object? v,int min,int max) {
  if(v is! num||!v.isFinite||v%1!=0||v<min||v>max)throw const FormatException('Invalid pricing value');
  return v.toInt();
}

class PricingVersion {
  const PricingVersion({required this.id,required this.base,required this.perKm,required this.minimum,
    required this.commission,required this.createdAt,this.createdBy,this.perKg,this.minWeightG=100,this.maxWeightG=30000});
  final String id;
  final int base,perKm,minimum,commission;
  final int? perKg;
  final int minWeightG,maxWeightG;
  final DateTime createdAt;
  final String? createdBy;
  factory PricingVersion.fromJson(Object? v) {
    if(v is! Map||v['id'] is! String||v['created_at'] is! String)throw const FormatException('Invalid pricing version');
    return PricingVersion(id:v['id'] as String,base:_number(v['base_dzd'],50,300),
      perKm:_number(v['per_km_dzd'],20,100),minimum:_number(v['minimum_dzd'],100,500),
      commission:_number(v['commission_pct'],0,30),createdAt:DateTime.parse(v['created_at'] as String),
      createdBy:v['created_by'] is String?v['created_by'] as String:null,
      perKg:v['parcel_per_kg_dzd']==null?null:_number(v['parcel_per_kg_dzd'],0,100),
      minWeightG:v['parcel_min_weight_g']==null?100:_number(v['parcel_min_weight_g'],100,100000),
      maxWeightG:v['parcel_max_weight_g']==null?30000:_number(v['parcel_max_weight_g'],100,100000));
  }
  int fare(int meters)=>math.max(minimum,base+((meters*perKm+500)~/1000));
  int cut(int fare)=>(fare*commission+50)~/100;
}

class PricingSnapshot {
  const PricingSnapshot({required this.current,required this.history,required this.pricedCompleted,
    required this.commissionTotal,required this.driverTotal});
  final PricingVersion current;
  final List<PricingVersion> history;
  final int pricedCompleted,commissionTotal,driverTotal;
  factory PricingSnapshot.fromJson(Object? v) {
    if(v is! Map||v['approved']!=true||v['history'] is! List||v['totals'] is! Map)throw const FormatException('Pricing access denied');
    final rows=v['history'] as List;
    if(rows.length>20)throw const FormatException('Pricing history too long');
    final totals=v['totals'] as Map;
    return PricingSnapshot(current:PricingVersion.fromJson(v['current']),
      history:List.unmodifiable(rows.map(PricingVersion.fromJson)),pricedCompleted:_number(totals['priced_completed'],0,9007199254740991),
      commissionTotal:_number(totals['commission_dzd'],0,9007199254740991),driverTotal:_number(totals['driver_net_dzd'],0,9007199254740991));
  }
}

class PricingPanel extends StatefulWidget {
  const PricingPanel({super.key,required this.language,required this.refreshVersion,required this.onChanged,this.parcel=false});
  final int language;
  final bool parcel;
  final DateTime? refreshVersion;
  final Future<void> Function() onChanged;
  @override
  State<PricingPanel> createState()=>_PricingPanelState();
}

class _PricingPanelState extends State<PricingPanel> with WidgetsBindingObserver {
  final _client=Supabase.instance.client;
  PricingSnapshot? _snapshot;
  bool _busy=false,_failed=false,_visible=true,_stale=false;
  int _generation=0;
  int _base=100,_perKm=40,_minimum=150,_commission=10,_distance=10;
  String? _editVersion,_message;
  int _weightG=1000,_perKg=10;
  String t(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  bool get _dirty{
    final v=_snapshot?.current;
    return v!=null&&(_editVersion!=v.id||_base!=v.base||_perKm!=v.perKm||_minimum!=v.minimum||_commission!=v.commission||(widget.parcel&&_perKg!=v.perKg));
  }
  int get _fare=>math.max(_minimum,_base+((_distance*1000*_perKm+500)~/1000))+(widget.parcel?(_weightG*_perKg+500)~/1000:0);
  int get _cut=>(_fare*_commission+50)~/100;
  void _reset(PricingVersion v){
    _base=v.base;_perKm=v.perKm;_minimum=v.minimum;_commission=v.commission;_perKg=v.perKg??10;_weightG=_weightG.clamp(v.minWeightG,v.maxWeightG).toInt();_editVersion=v.id;_stale=false;
  }
  @override
  void initState(){super.initState();WidgetsBinding.instance.addObserver(this);_load();}
  @override
  void didUpdateWidget(covariant PricingPanel old){
    super.didUpdateWidget(old);
    if(old.refreshVersion!=widget.refreshVersion&&!_busy)_load();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _visible=state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    if(!mounted)return;
    if(!_visible){
      _generation++;
      setState((){_snapshot=null;_busy=false;_message=null;_editVersion=null;_stale=false;});
    }else{_load();}
  }
  @override
  void dispose(){_generation++;WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> _load({bool reset=false}) async {
    if(!mounted||!_visible||_busy)return;
    final generation=++_generation;
    final dirty=_dirty&&!reset;
    setState((){_busy=true;_failed=false;});
    try{
      final data=await _client.rpc(widget.parcel?'deligo_admin_parcel_pricing_snapshot':'deligo_admin_pricing_snapshot').timeout(const Duration(seconds:15));
      final next=PricingSnapshot.fromJson(data);
      if(widget.parcel&&next.current.perKg==null)throw const FormatException('Weight tariff unavailable');
      if(mounted&&generation==_generation&&_visible)setState((){
        _snapshot=next;
        if(!dirty)_reset(next.current);
        else _stale=_editVersion!=next.current.id;
      });
    }catch(_){
      if(mounted&&generation==_generation)setState((){_snapshot=null;_editVersion=null;_failed=true;});
    }finally{if(mounted&&generation==_generation)setState(()=>_busy=false);}
  }
  String _result(String result)=>switch(result){
    'updated'=>t('تم حفظ تعريفة جديدة للطلبات القادمة فقط.','Nouveau tarif enregistré pour les prochaines demandes.','New tariff saved for future requests only.'),
    'version_changed'=>t('عدّل مدير آخر التعريفة. تم تحديث القيم؛ راجعها قبل الحفظ.','Un autre admin a modifié le tarif. Vérifiez les valeurs actualisées.','Another admin changed the tariff. Review the refreshed values.'),
    'no_change'=>t('لا توجد تغييرات جديدة.','Aucune modification.','No changes.'),
    'invalid_values'=>t('القيم خارج نطاق الاختبار.','Valeurs hors limites de test.','Values outside test limits.'),
    _=>t('تعذر تأكيد الحفظ. تحقق من التعريفة الحالية.','Enregistrement non confirmé. Vérifiez le tarif.','Save not confirmed. Check the current tariff.'),
  };
  Future<void> _save() async {
    if(_busy||_stale||!_dirty||_editVersion==null||_snapshot==null)return;
    final version=_editVersion!;
    final base=_base,km=_perKm,minimum=_minimum,commission=_commission,kg=_perKg;
    final accepted=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(t('حفظ تعريفة جديدة؟','Enregistrer un nouveau tarif ?','Save new tariff?')),
      content:Text(t('ستطبق على الطلبات التجريبية الجديدة لهذه الخدمة فقط. الأسعار السابقة لا تتغير ولا توجد دفعات حقيقية.',
        'Applicable aux futures demandes test de ce service uniquement. Les anciens prix restent inchangés.',
        'Applies only to new test requests for this service. Existing prices stay unchanged; no real payments.')+
        '\n\n$base DZD + $km DZD/km · Min $minimum DZD · $commission%'+(widget.parcel?' · $kg DZD/kg':'')),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(t('تراجع','Retour','Go back'))),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(t('تأكيد','Confirmer','Confirm')))],
    ));
    if(!mounted||accepted!=true||_busy||!_visible||_snapshot==null)return;
    if(_snapshot!.current.id!=version||_stale){await _load(reset:true);return;}
    final generation=++_generation;
    setState(()=>_busy=true);
    try{
      final result=await _client.rpc(widget.parcel?'deligo_admin_set_parcel_weight_pricing':'deligo_admin_set_test_pricing',params:{
        'p_expected_version':version,'p_base':base,'p_per_km':km,'p_minimum':minimum,'p_commission_pct':commission,
        if(widget.parcel)'p_per_kg':kg,
      }).timeout(const Duration(seconds:18));
      if(result is! String)throw const FormatException('Invalid result');
      if(mounted&&generation==_generation)setState(()=>_message=_result(result));
    }catch(_){if(mounted&&generation==_generation)setState(()=>_message=_result('unknown'));}
    finally{if(mounted&&generation==_generation)setState(()=>_busy=false);}
    if(mounted){await _load(reset:true);if(mounted)await widget.onChanged();}
  }
  Widget _panel(Widget child)=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(
    color:Colors.white,border:Border.all(color:const Color(0xFFDFE8E2)),borderRadius:BorderRadius.circular(16)),child:child);
  Widget _slider(String label,int value,int min,int max,String suffix,ValueChanged<int> set)=>Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(label,style:const TextStyle(fontWeight:FontWeight.w700))),
        Text('$value $suffix',textDirection:TextDirection.ltr,style:const TextStyle(color:_green,fontWeight:FontWeight.w800))]),
      Slider(min:min.toDouble(),max:max.toDouble(),divisions:max-min,value:value.toDouble(),label:'$value',
        onChanged:_busy?null:(v)=>setState(()=>set(v.round()))),
    ]);
  Widget _large(String label,int amount,String suffix)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(label,style:const TextStyle(color:_muted,fontSize:12)),
    Text('$amount $suffix',textDirection:TextDirection.ltr,style:const TextStyle(color:_green,fontSize:23,fontWeight:FontWeight.w900)),
  ]);
  String _date(DateTime date){final d=date.toLocal();String pad(int n)=>n.toString().padLeft(2,'0');return '${pad(d.day)}/${pad(d.month)}/${d.year} ${pad(d.hour)}:${pad(d.minute)}';}
  @override
  Widget build(BuildContext context) {
    final s=_snapshot;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text(widget.parcel?t('تسعير الطرود التجريبي','Tarifs colis test','Test parcel pricing'):t('التسعير والعمولات التجريبية','Tarifs et commissions test','Test pricing and commission'),style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800))),
        IconButton(tooltip:t('تحديث التعريفة','Actualiser le tarif','Refresh tariff'),onPressed:_busy?null:()=>_load(reset:true),icon:const Icon(Icons.refresh,color:_green))]),
      const SizedBox(height:8),
      Text(t('تطبق التعريفة المحفوظة على الطلبات الجديدة فقط. لا تسوية أو دفع حقيقي.',
        'Le tarif enregistré s’applique aux nouvelles demandes seulement. Aucun paiement réel.','Saved rates apply only to new requests. No real settlement or payment.'),style:const TextStyle(color:_muted)),
      if(_busy)const LinearProgressIndicator(),
      if(_message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(_message!,style:const TextStyle(fontWeight:FontWeight.w600))),
      if(_failed)Text(t('تعذر التحقق من التعريفة أو الصلاحية. تحقق من تحديث SQL 0022 للطرود.',
        'Tarif ou accès indisponible. Vérifiez SQL 0013.','Tariff or access unavailable. Check SQL 0013.'),style:const TextStyle(color:_red)),
      if(s!=null)...[
        const SizedBox(height:12),
        if(_stale)Padding(padding:const EdgeInsets.only(bottom:10),child:Text(t('تم تغيير التعريفة في جلسة أخرى. حدّث القيم قبل الحفظ.',
          'Le tarif a changé dans une autre session. Actualisez avant de sauvegarder.','The tariff changed in another session. Refresh before saving.'),style:const TextStyle(color:_red))),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(t('إعدادات التعريفة','Paramètres du tarif','Tariff settings'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
          const SizedBox(height:5),
          Text('${t('التعريفة الحالية','Tarif actuel','Current tariff')}: ${s.current.base} + ${s.current.perKm}/km · Min ${s.current.minimum} · ${s.current.commission}%',
            textDirection:TextDirection.ltr,style:const TextStyle(color:_muted)),
          const SizedBox(height:14),
          if(widget.parcel)_slider(t('السعر لكل كيلوغرام','Prix par kilogramme','Price per kilogram'),_perKg,0,100,'DZD/kg',(v)=>_perKg=v),
          _slider(t('سعر الانطلاق','Prix de départ','Base fare'),_base,50,300,'DZD',(v)=>_base=v),
          _slider(t('السعر لكل كيلومتر','Prix par km','Price per km'),_perKm,20,100,'DZD',(v)=>_perKm=v),
          _slider(t('الحد الأدنى','Minimum','Minimum fare'),_minimum,100,500,'DZD',(v)=>_minimum=v),
          _slider(t('عمولة Deligo','Commission Deligo','Deligo commission'),_commission,0,30,'%',(v)=>_commission=v),
          const SizedBox(height:10),
          Wrap(spacing:10,runSpacing:10,children:[
            FilledButton.icon(onPressed:_busy||_stale||!_dirty?null:_save,icon:const Icon(Icons.save_outlined),label:Text(t('حفظ التعريفة','Enregistrer le tarif','Save tariff'))),
            OutlinedButton(onPressed:_busy?null:()=>setState(()=>_reset(s.current)),child:Text(t('إعادة القيم المحفوظة','Rétablir le tarif enregistré','Reset saved values'))),
          ]),
        ])),
        const SizedBox(height:14),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(t('محاكاة السعر للخيارات أعلاه','Simulation des valeurs ci-dessus','Preview the values above'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
          const SizedBox(height:12),
          _slider(t('مسافة الرحلة','Distance','Ride distance'),_distance,1,50,'km',(v)=>_distance=v),
          if(widget.parcel)...[
            Text(t('وزن المحاكاة','Poids simulé','Preview weight')+': ${(_weightG/1000).toStringAsFixed(3)} kg'),
            if(s.current.maxWeightG>s.current.minWeightG)Slider(
              min:s.current.minWeightG/1000,max:s.current.maxWeightG/1000,
              value:_weightG.clamp(s.current.minWeightG,s.current.maxWeightG)/1000,
              onChanged:_busy?null:(v)=>setState(()=>_weightG=(v*1000).round())),
            Text(t('يمكن تعديل حدود الوزن في صفحة المطاعم وإعدادات الخدمات.','Limites modifiables dans Restaurants et services.','Adjust weight limits in Restaurants & services.')),
            const SizedBox(height:10),
          ],
          _large(t('السعر التقديري','Prix estimé','Estimated fare'),_fare,'DZD'),
          const SizedBox(height:10),
          ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(
            value:_fare==0?0.0:(_fare-_cut)/_fare,minHeight:12,backgroundColor:const Color(0xFFDFA044),valueColor:const AlwaysStoppedAnimation(_green))),
          const SizedBox(height:12),
          Wrap(spacing:35,runSpacing:12,children:[
            _large(t('حصة السائق المقدرة','Part chauffeur estimée','Estimated driver share'),_fare-_cut,'DZD'),
            _large(t('عمولة Deligo المقدرة','Commission Deligo estimée','Estimated Deligo commission'),_cut,'DZD'),
          ]),
        ])),
        const SizedBox(height:14),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(widget.parcel?t('تقديرات الطرود المسلمة تجريبيًا','Estimations colis livrés','Delivered parcel estimates'):t('تقديرات الرحلات المكتملة ذات التعريفة المحفوظة','Estimations des courses terminées tarifées','Completed rides with stored splits'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
          const SizedBox(height:14),
          Wrap(spacing:30,runSpacing:12,children:[
            _large((widget.parcel?t('عدد الطرود','Colis','Parcels'):t('عدد الرحلات','Courses','Rides')),s.pricedCompleted,''),
            _large(t('مجموع العمولة المقدرة','Commission estimée totale','Estimated total commission'),s.commissionTotal,'DZD'),
            _large(t('مجموع حصص السائقين','Total parts chauffeurs','Estimated driver shares'),s.driverTotal,'DZD'),
          ]),
          const SizedBox(height:8),
          Text(t('لا تشمل الرحلات القديمة دون توزيع محفوظ. ليست أرصدة أو إيرادات حقيقية.',
            'Hors anciennes courses sans répartition enregistrée. Aucun revenu réel.',
            'Excludes older rides without stored splits. Not balances or real revenue.'),style:const TextStyle(color:_muted)),
        ])),
        const SizedBox(height:14),
        _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(t('سجل تغييرات التعريفة','Historique des tarifs','Tariff change history'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800)),
          for(final v in s.history)...[
            const Divider(height:22),
            Row(children:[Expanded(child:Text(_date(v.createdAt),style:const TextStyle(fontWeight:FontWeight.w700))),
              if(v.id==s.current.id)Text(t('الحالية','Actuel','Current'),style:const TextStyle(color:_green,fontWeight:FontWeight.w700))]),
            Text('${v.base} DZD + ${v.perKm} DZD/km · Min ${v.minimum} · ${v.commission}%',textDirection:TextDirection.ltr),
            Text(v.createdBy==null?t('التعريفة الأولية','Tarif initial','Initial tariff'):'Admin: ${v.createdBy}',style:const TextStyle(fontSize:12,color:_muted)),
          ],
        ])),
      ],
    ]);
  }
}
