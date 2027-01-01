import 'dart:async';
import 'parcel_weight.dart';
import 'partner_portal.dart';
import 'package:flutter/material.dart';
// DELIGO43: grouped manager navigation
import 'admin_navigation.dart';
import 'platform_overview.dart';
import 'food_orders.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_access.dart';
import 'release_settings.dart';
import 'special_admin_panel.dart';
import 'vehicle_admin_panel.dart';
import 'release_account.dart';
import 'admin_api.dart';
import 'driver_applications.dart';
import 'pricing_panel.dart';
import 'dispatch_settings.dart';
import 'admin_support.dart';
import 'driver_directory.dart';
import 'deligo_design.dart';
import 'test_ledger.dart';

import 'notification_bell.dart';

const green = Color(0xFF075443);
const deep = Color(0xFF171F1D);
const ink = Color(0xFF17201E);
const muted = Color(0xFF52645E);
const paper = Color(0xFFF6F5F0);
const line = Color(0xFFDFE8E2);
const red = Color(0xFF9B382C);
const orange = Color(0xFF986017);

String tr(int lang, String ar, String fr, String en) => [ar, fr, en][lang];
String shortId(String id) => id.length > 8 ? id.substring(0, 8) : id;
String dateText(DateTime value) {
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2,'0');
  return '${two(d.day)}/${two(d.month)}/${d.year}  ${two(d.hour)}:${two(d.minute)}';
}
String grouped(int n) {
  final s = n.toString();
  return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      !key.trim().startsWith('sb_publishable_')) {
    runApp(const SetupError());
    return;
  }
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(body: Center(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('جارٍ الاتصال بـ Deligo…'),
      ],
    ))),
  ));
  try {
    await Supabase.initialize(url:url.trim(), publishableKey:key.trim(),authOptions:const FlutterAuthClientOptions(authFlowType:AuthFlowType.pkce)).timeout(const Duration(seconds:25));
    runApp(const DeligoAdminApp());
  } catch (_) {
    runApp(const SetupError());
  }
}

class SetupError extends StatelessWidget {
  const SetupError({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner:false,
    home:Scaffold(body:Center(child:Padding(padding:EdgeInsets.all(24),
      child:Text('تعذر إعداد Supabase. شغّل Deligo Admin باستخدام dev-config.json المحفوظ.',
        textDirection:TextDirection.rtl)))),
  );
}

class DeligoAdminApp extends StatefulWidget {
  const DeligoAdminApp({super.key});
  @override
  State<DeligoAdminApp> createState() => _DeligoAdminAppState();
}

class _DeligoAdminAppState extends State<DeligoAdminApp> {
  int _language = 0;
  late final Stream<AuthState> _auth = Supabase.instance.client.auth.onAuthStateChange;
  void _change(int value) => setState(() => _language = value);
  @override
  Widget build(BuildContext context) => MaterialApp(
    title:'Deligo Admin',debugShowCheckedModeBanner:false,
    theme:deligoTheme(admin:true),
    home:Directionality(
      textDirection:_language==0?TextDirection.rtl:TextDirection.ltr,
      child:StreamBuilder<AuthState>(stream:_auth,builder:(context,snapshot) {
        final session = Supabase.instance.client.auth.currentSession;
        if (session == null) return DeligoAccessPage(role:'admin',language:_language,onLanguage:_change);
        return DeligoRecoveryGate(language:_language,child:PartnerPortalGate(key:ValueKey(session.user.id),language:_language,onLanguage:_change,adminBuilder:()=>AdminHome(key:ValueKey(session.user.id),language:_language,onLanguage:_change)));
      }),
    ),
  );
}

class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key,required this.language,required this.onLanguage});
  final int language;
  final ValueChanged<int> onLanguage;
  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip:tr(language,'اللغة','Langue','Language'),initialValue:language,
    icon:const Icon(Icons.language_rounded,color:green),
    onSelected:onLanguage,
    itemBuilder:(_)=>const [
      PopupMenuItem(value:0,child:Text('العربية')),
      PopupMenuItem(value:1,child:Text('Français')),
      PopupMenuItem(value:2,child:Text('English')),
    ],
  );
}

class AdminLogin extends StatefulWidget {
  const AdminLogin({super.key,required this.language,required this.onLanguage});
  final int language;
  final ValueChanged<int> onLanguage;
  @override
  State<AdminLogin> createState() => _AdminLoginState();
}
class _AdminLoginState extends State<AdminLogin> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _hidden = true;
  bool _failed = false;
  bool _partnerRegistered=false;
  String t(String ar,String fr,String en)=>tr(widget.language,ar,fr,en);
  @override
  void dispose() {_email.dispose();_password.dispose();super.dispose();}
  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {_busy=true;_failed=false;_partnerRegistered=false;});
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email:_email.text.trim(),password:_password.text);
    } catch (_) {
      if(mounted) setState(()=>_failed=true);
    } finally {
      if(mounted) setState(()=>_busy=false);
    }
  }
  Future<void> _registerPartner() async {
    if(_busy||!_form.currentState!.validate())return;
    if(_password.text.length<8){setState(()=>_failed=true);return;}
    setState((){_busy=true;_failed=false;_partnerRegistered=false;});
    try{
      await Supabase.instance.client.auth.signUp(email:_email.text.trim(),password:_password.text);
      if(mounted)setState(()=>_partnerRegistered=true);
    }catch(_){if(mounted)setState(()=>_failed=true);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(backgroundColor:paper,title:const Text('Deligo Admin',style:TextStyle(fontWeight:FontWeight.w900,color:green)),
      actions:[LanguageMenu(language:widget.language,onLanguage:widget.onLanguage),const SizedBox(width:12)]),
    body:SafeArea(child:Center(child:SingleChildScrollView(
      padding:const EdgeInsets.all(24),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:450),
        child:Container(padding:const EdgeInsets.all(28),decoration:BoxDecoration(
          color:Colors.white,border:Border.all(color:line),borderRadius:BorderRadius.circular(24)),
          child:Form(key:_form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Align(alignment:AlignmentDirectional.centerStart,child:Container(padding:const EdgeInsets.all(15),
              decoration:BoxDecoration(color:green,borderRadius:BorderRadius.circular(16)),
              child:const Icon(Icons.admin_panel_settings_outlined,color:Colors.white,size:36))),
            const SizedBox(height:22),
            Text(t('دخول الإدارة أو المطعم','Connexion admin ou restaurant','Admin or restaurant sign in'),
              style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900,color:ink)),
            const SizedBox(height:8),
            Text(t('حساب المدير المعتمد أو حساب مستقل لصاحب المطعم.','Compte administrateur approuvé ou compte restaurant distinct.','Approved admin account or separate restaurant account.'),style:const TextStyle(color:muted)),
            const SizedBox(height:24),
            TextFormField(controller:_email,keyboardType:TextInputType.emailAddress,textDirection:TextDirection.ltr,
              decoration:InputDecoration(labelText:t('البريد الإلكتروني','E-mail','Email'),prefixIcon:const Icon(Icons.mail_outline)),
              enabled:!_busy,validator:(v)=>(v??'').contains('@')?null:t('أدخل البريد الإلكتروني','Saisissez votre e-mail','Enter an email')),
            const SizedBox(height:14),
            TextFormField(controller:_password,obscureText:_hidden,enabled:!_busy,
              decoration:InputDecoration(labelText:t('كلمة المرور','Mot de passe','Password'),prefixIcon:const Icon(Icons.lock_outline),
                suffixIcon:IconButton(onPressed:()=>setState(()=>_hidden=!_hidden),icon:Icon(_hidden?Icons.visibility_outlined:Icons.visibility_off_outlined))),
              validator:(v)=>(v??'').isEmpty?t('أدخل كلمة المرور','Saisissez le mot de passe','Enter your password'):null,
              onFieldSubmitted:(_)=>_signIn()),
            if(_failed) Padding(padding:const EdgeInsets.only(top:10),
              child:Text(t('تعذر الدخول. تحقق من الحساب والاتصال.','Connexion impossible. Vérifiez le compte et le réseau.','Sign in failed. Check account and connection.'),style:const TextStyle(color:red))),
            const SizedBox(height:20),
            FilledButton(onPressed:_busy?null:_signIn,child:Text(_busy?t('جاري الدخول…','Connexion…','Signing in…'):t('دخول','Se connecter','Sign in'))),
            TextButton(onPressed:_busy?null:_registerPartner,child:Text(t('إنشاء حساب مطعم (كلمة مرور 8 أحرف على الأقل)','Créer un compte restaurant (8 caractères min.)','Create restaurant account (8 character password minimum)'))),
            if(_partnerRegistered)Text(t('تحقق من بريدك لتأكيد الحساب، ثم سجل الدخول.','Confirmez votre e-mail, puis connectez-vous.','Confirm your email, then sign in.')),
          ])),
        ),
      ),
    ))),
  );
}

enum AdminPage { overview, riders, drivers, applications, rides, parcels, pricing, parcelPricing, dispatch, partners, support, finance, special, fleet, release, audit, foodOrders, platform }

class AdminHome extends StatefulWidget {
  const AdminHome({super.key,required this.language,required this.onLanguage,this.loadSnapshot,this.onLogout,this.manageAccount});
  final int language;
  final ValueChanged<int> onLanguage;
  final Future<AdminSnapshot> Function()? loadSnapshot;
  final Future<void> Function()? onLogout;
  final Future<String> Function(String,String,String)? manageAccount;
  @override
  State<AdminHome> createState()=>_AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> with WidgetsBindingObserver {
  final _scroll=ScrollController();
  final _search=TextEditingController();
  Timer? _timer;
  AdminSnapshot? _snapshot;
  DateTime? _lastUpdate;
  AdminPage _page=AdminPage.overview;
  AdminRideState? _rideFilter;
  bool? _enabledFilter;
  bool _loading=false;
  bool _failed=false;
  bool _logoutFailed=false;
  bool _foreground=true;
  bool _signingOut=false;
  bool _mutating=false;
  bool _dialogOpen=false;
  BuildContext? _dialogContext;
  String? _notice;
  bool _noticeError=false;
  int _generation=0;
  String t(String ar,String fr,String en)=>tr(widget.language,ar,fr,en);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state=WidgetsBinding.instance.lifecycleState;
    _foreground=state==null||state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    _refresh();
    _timer=Timer.periodic(const Duration(seconds:30),(_){
      if(_foreground&&_snapshot?.approved==true&&!_loading&&!_signingOut&&!_mutating&&!_dialogOpen) _refresh();
    });
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground=state==AppLifecycleState.resumed||state==AppLifecycleState.inactive;
    if(!mounted)return;
    if(!_foreground) {
      // Do not leave administrative data visible after hiding the application.
      _generation++;
      _dismissAdminDialog();
      setState((){_snapshot=null;_lastUpdate=null;_loading=false;_notice=null;});
    } else {
      _refresh();
    }
  }
  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();_search.dispose();
    super.dispose();
  }
  Future<void> _refresh() async {
    if(!mounted||_loading||!_foreground||_signingOut)return;
    final generation=++_generation;
    setState((){_loading=true;_failed=false;});
    try {
      final snapshot=await (widget.loadSnapshot??const AdminApi().snapshot)();
      if(mounted&&generation==_generation&&!snapshot.approved) _dismissAdminDialog();
      if(mounted&&generation==_generation&&_foreground) setState((){
        _snapshot=snapshot;
        _lastUpdate=snapshot.approved?DateTime.now():null;
      });
    } catch (_) {
      if(mounted&&generation==_generation) _dismissAdminDialog();
      if(mounted&&generation==_generation) setState((){
        _snapshot=null;_lastUpdate=null;_failed=true;
      });
    } finally {
      if(mounted&&generation==_generation)setState(()=>_loading=false);
    }
  }
  Future<void> _logout() async {
    if(_signingOut||_mutating)return;
    _dismissAdminDialog();
    _generation++;
    setState((){_snapshot=null;_lastUpdate=null;_loading=false;_failed=false;_logoutFailed=false;_signingOut=true;_notice=null;});
    try {
      if(widget.onLogout!=null) {
        await widget.onLogout!();
      } else {
        await Supabase.instance.client.auth.signOut();
      }
    } catch (_) {
      if(mounted)setState(()=>_logoutFailed=true);
    } finally {
      if(mounted)setState(()=>_signingOut=false);
    }
  }
  void _navigate(AdminPage page) {
    setState((){_page=page;_search.clear();_rideFilter=null;_enabledFilter=null;});
    if(_scroll.hasClients)_scroll.jumpTo(0);
  }
  String _pageName(AdminPage page)=>switch(page){
    AdminPage.overview=>t('نظرة عامة','Vue d’ensemble','Overview'),
    AdminPage.riders=>t('الزبائن','Passagers','Riders'),
    AdminPage.drivers=>t('السائقون','Chauffeurs','Drivers'),
    AdminPage.applications=>t('طلبات السائقين','Demandes chauffeurs','Applications'),
    AdminPage.rides=>t('الرحلات','Courses','Rides'),
    AdminPage.parcels=>t('طلبات الطرود','Colis','Parcels'),
    AdminPage.parcelPricing=>t('تسعير الطرود','Tarifs colis','Parcel pricing'),
    AdminPage.pricing=>t('التسعير والعمولات','Tarifs et commissions','Pricing & commission'),
    AdminPage.dispatch=>t('توزيع الطلبات','Répartition','Dispatch'),
    AdminPage.support=>t('الدعم والشكاوى','Support','Support'),
    AdminPage.finance=>t('الملخص المالي','Bilan estimatif','Estimated finance'),
    AdminPage.partners=>t('المطاعم','Restaurants','Restaurants'),
    AdminPage.special=>t('الخدمات الإضافية','Services supplémentaires','Additional services'),
    AdminPage.fleet=>t('المركبات','Véhicules','Vehicles'),
    AdminPage.release=>t('إعدادات المنصة','Paramètres plateforme','Platform settings'),
    AdminPage.audit=>t('سجل الإدارة','Journal admin','Admin audit'),
    AdminPage.foodOrders=>t('طلبات المطاعم','Commandes repas','Food orders'),
    AdminPage.platform=>t('جاهزية الخدمات','État des services','Service readiness'),
  };
  IconData _pageIcon(AdminPage page)=>switch(page){
    AdminPage.overview=>Icons.dashboard_outlined,
    AdminPage.riders=>Icons.groups_outlined,
    AdminPage.drivers=>Icons.directions_car_outlined,
    AdminPage.applications=>Icons.assignment_ind_outlined,
    AdminPage.rides=>Icons.route_outlined,
    AdminPage.parcels=>Icons.inventory_2_outlined,
    AdminPage.parcelPricing=>Icons.local_shipping_outlined,
    AdminPage.pricing=>Icons.price_change_outlined,
    AdminPage.dispatch=>Icons.my_location,
    AdminPage.support=>Icons.support_agent_outlined,
    AdminPage.finance=>Icons.account_balance_wallet_outlined,
    AdminPage.partners=>Icons.storefront_outlined,
    AdminPage.special=>Icons.grid_view_rounded,
    AdminPage.fleet=>Icons.directions_car_outlined,
    AdminPage.release=>Icons.settings_suggest_outlined,
    AdminPage.audit=>Icons.history_rounded,
    AdminPage.foodOrders=>Icons.receipt_long_outlined,
    AdminPage.platform=>Icons.monitor_heart_outlined,
  };
  Widget _panel(Widget child,{EdgeInsetsGeometry padding=const EdgeInsets.all(18)})=>Container(
    padding:padding,decoration:BoxDecoration(color:Colors.white,border:Border.all(color:line),
      borderRadius:BorderRadius.circular(17)),child:child);
  Widget _badge(String text,Color color)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
    decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(8)),
    child:Text(text,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w700)));
  Widget _navigation({required bool drawer})=>DeligoAdminNavigation(
    language:widget.language,
    items:[for(final page in AdminPage.values) DeligoAdminNavItem(
      id:page.name,label:_pageName(page),icon:_pageIcon(page),selected:_page==page,
      onTap:(){_navigate(page);if(drawer)Navigator.of(context).pop();},
    )],
  );
  
  Widget _metric(IconData icon,String title,String value,String detail)=>_panel(Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:const Color(0xFFE1F1EA),
          borderRadius:BorderRadius.circular(12)),child:Icon(icon,color:green,size:23)),
        const SizedBox(width:10),Expanded(child:Text(title,style:const TextStyle(color:muted,fontWeight:FontWeight.w600))),
      ]),
      const SizedBox(height:14),
      Text(value,textDirection:TextDirection.ltr,style:const TextStyle(color:ink,fontSize:30,fontWeight:FontWeight.w900)),
      const SizedBox(height:4),Text(detail,style:const TextStyle(color:muted,fontSize:12)),
    ]));
  Widget _miniBar(String label,int count,int total,Color color)=>Padding(padding:const EdgeInsets.only(top:14),
    child:Column(children:[
      Row(children:[Expanded(child:Text(label,style:const TextStyle(color:ink))),Text(grouped(count),style:const TextStyle(fontWeight:FontWeight.w800))]),
      const SizedBox(height:7),
      ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(
        value:total==0?0.0:(count/total).clamp(0.0,1.0).toDouble(),minHeight:8,
        backgroundColor:const Color(0xFFEBF0ED),valueColor:AlwaysStoppedAnimation(color))),
    ]));
  Color _stateColor(AdminRideState state)=>switch(state){
    AdminRideState.waiting=>orange,
    AdminRideState.cancelled||AdminRideState.endedEarly=>red,
    AdminRideState.completed=>green,
    _=>const Color(0xFF315D99),
  };
  String _stateName(AdminRideState state)=>switch(state){
    AdminRideState.waiting=>t('في الانتظار','En attente','Waiting'),
    AdminRideState.accepted=>t('مقبولة','Acceptée','Accepted'),
    AdminRideState.arrived=>t('وصل السائق','Chauffeur arrivé','Driver arrived'),
    AdminRideState.inProgress=>t('جارية','En cours','In progress'),
    AdminRideState.completed=>t('مكتملة','Terminée','Completed'),
    AdminRideState.cancelled=>t('ملغاة','Annulée','Cancelled'),
    AdminRideState.endedEarly=>t('إنهاء مبكر','Fin anticipée','Ended early'),
  };
  String _reason(String? reason)=>switch(reason){
    'change_of_plan'=>t('تغيير الخطة','Changement de programme','Change of plans'),
    'waiting'=>t('مدة الانتظار','Attente','Waiting'),
    'pickup'=>t('نقطة الالتقاء','Point de départ','Pickup'),
    'vehicle'=>t('السيارة','Véhicule','Vehicle'),
    'other'=>t('سبب آخر','Autre','Other'),
    _=>'—',
  };
  String _actor(String? actor)=>switch(actor){
    'rider'=>t('الزبون','Passager','Rider'),
    'driver'=>t('السائق','Chauffeur','Driver'),
    _=>'—',
  };
  Widget _heading(String title,{Widget? action})=>Row(children:[
    Expanded(child:Text(title,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800,color:ink))),
    if(action!=null)action,
  ]);
  Widget _empty()=>Padding(padding:const EdgeInsets.symmetric(vertical:24),child:Center(child:Text(
    t('لا توجد نتائج','Aucun résultat','No results'),style:const TextStyle(color:muted))));
  Widget _id(String? id)=>id==null?const Text('—'):Tooltip(message:id,child:SelectableText('#${shortId(id)}',textDirection:TextDirection.ltr,
    style:const TextStyle(fontWeight:FontWeight.w700,color:ink)));
  Widget _table(List<DataColumn> columns,List<DataRow> rows)=>LayoutBuilder(builder:(context,c){
    if(rows.isEmpty)return _empty();
    return SingleChildScrollView(scrollDirection:Axis.horizontal,
      child:ConstrainedBox(constraints:BoxConstraints(minWidth:c.maxWidth),
        child:DataTable(columns:columns,rows:rows,columnSpacing:25,horizontalMargin:12,
          headingRowColor:WidgetStateProperty.all(const Color(0xFFF3F7F4)),
          headingTextStyle:const TextStyle(fontWeight:FontWeight.w700,color:muted))));
  });
  DataColumn _column(String label)=>DataColumn(label:Text(label));
  Widget _ridesTable(List<AdminRide> rides,{bool compact=false})=>_table([
    _column(t('الطلب','Demande','Request')),
    _column(t('الخدمة','Service','Service')),
    _column(t('الحالة','Statut','Status')),
    if(!compact)_column(t('الزبون','Passager','Rider')),
    if(!compact)_column(t('السائق','Chauffeur','Driver')),
    _column(t('السعر التقديري','Prix estimé','Estimated fare')),
    if(!compact)_column(t('المسافة / المدة','Distance / durée','Distance / duration')),
    if(!compact)_column(t('سبب الإغلاق','Motif de clôture','Closure reason')),
    if(!compact)_column(t('التفاصيل','Détails','Details')),
    _column(t('التاريخ','Date','Date')),
  ],rides.map((ride)=>DataRow(cells:[
    DataCell(_id(ride.id)),
    DataCell(Text(ride.isFood?t('طعام','Repas','Food'):ride.isParcel?t('طرد','Colis','Parcel'):t('تنقل','Course','Ride'))),
    DataCell(_badge(_stateName(ride.state),_stateColor(ride.state))),
    if(!compact)DataCell(_id(ride.riderId)),
    if(!compact)DataCell(_id(ride.driverId)),
    DataCell(Text('${grouped(ride.fare)} DZD',textDirection:TextDirection.ltr,style:const TextStyle(fontWeight:FontWeight.w700))),
    if(!compact)DataCell(Text('${(ride.distance/1000).toStringAsFixed(1)} km · ${(ride.duration/60).ceil()} min',textDirection:TextDirection.ltr)),
    if(!compact)DataCell(Text(ride.closeReason==null?'—':'${_actor(ride.closedBy)} · ${_reason(ride.closeReason)}')),
    if(!compact)DataCell(TextButton(onPressed:()=>_rideDetails(ride),child:Text(t('عرض','Voir','View')))),
    DataCell(Text(dateText(ride.createdAt),textDirection:TextDirection.ltr)),
  ])).toList());
  Widget _serviceBreakdown(AdminSnapshot snapshot){
    final rows=snapshot.rides;
    final counts=[rows.where((r)=>!r.isDelivery).length,rows.where((r)=>r.isFood).length,rows.where((r)=>r.isParcel).length];
    final titles=[t('تنقل','Courses','Rides'),t('وجبات','Repas','Food'),t('طرود','Colis','Parcels')];
    const icons=[Icons.directions_car_outlined,Icons.restaurant_outlined,Icons.inventory_2_outlined];
    return _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _heading(t('نشاط الخدمات','Activité par service','Service activity')),
      const SizedBox(height:4),
      Text(t('حسب الطلبات المحمّلة فقط','Demandes chargées uniquement','Loaded requests only'),style:const TextStyle(color:muted,fontSize:12)),
      const SizedBox(height:12),
      for(var i=0;i<3;i++)...[
        Row(children:[Icon(icons[i],color:green,size:21),const SizedBox(width:8),
          Expanded(child:Text(titles[i],style:const TextStyle(fontWeight:FontWeight.w700))),
          Text(grouped(counts[i]),style:const TextStyle(fontWeight:FontWeight.w800))]),
        const SizedBox(height:6),
        ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(
          value:rows.isEmpty?0:counts[i]/rows.length,minHeight:10,backgroundColor:const Color(0xFFE8EEE8),
          color:const Color(0xFF15936E))),
        const SizedBox(height:12),
      ],
      const Divider(),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:()=>_navigate(AdminPage.rides),icon:const Icon(Icons.route_outlined),label:Text(t('الرحلات','Courses','Rides'))),
        OutlinedButton.icon(onPressed:()=>_navigate(AdminPage.foodOrders),icon:const Icon(Icons.restaurant_outlined),label:Text(t('الوجبات','Repas','Food'))),
        OutlinedButton.icon(onPressed:()=>_navigate(AdminPage.parcels),icon:const Icon(Icons.inventory_2_outlined),label:Text(t('الطرود','Colis','Parcels'))),
      ]),
    ]));
  }
  Widget _overview(AdminSnapshot snapshot) {
    final s=snapshot.stats!;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(t('مركز العمليات','Centre des opérations','Operations center'),style:const TextStyle(fontSize:28,fontWeight:FontWeight.w900,color:ink)),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,c){
        final n=c.maxWidth>=920?4:c.maxWidth>=520?2:1;
        final width=(c.maxWidth-14*(n-1))/n;
        return Wrap(spacing:14,runSpacing:14,children:[
          SizedBox(width:width,child:_metric(Icons.groups_outlined,t('حسابات الزبائن','Comptes passagers','Rider accounts'),grouped(s['riders_total']),
            '${grouped(s['riders_enabled'])} ${t('معتمدة','autorisés','approved')}')),
          SizedBox(width:width,child:_metric(Icons.directions_car_outlined,t('حسابات السائقين','Comptes chauffeurs','Driver accounts'),grouped(s['drivers_total']),
            '${grouped(s['drivers_enabled'])} ${t('معتمدة','autorisés','approved')}')),
          SizedBox(width:width,child:_metric(Icons.route_outlined,t('الطلبات التجريبية','Demandes test','Test requests'),grouped(s['rides_total']),
            '${grouped(s['active'])} ${t('نشطة','actives','active')}')),
          SizedBox(width:width,child:_metric(Icons.check_circle_outline,t('الطلبات المكتملة','Demandes terminées','Completed requests'),grouped(s['completed']),
            t('لا توجد مدفوعات حقيقية','Aucun paiement réel','No real payments'))),
        ]);
      }),
      const SizedBox(height:18),
      LayoutBuilder(builder:(context,c){
        final side=c.maxWidth>=740;
        Widget states=_panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _heading(t('حالات الطلبات','Statuts des demandes','Request status')),
          _miniBar(t('في الانتظار','En attente','Waiting'),s['waiting'],s['rides_total'],orange),
          _miniBar(t('نشطة','Actives','Active'),s['active'],s['rides_total'],const Color(0xFF315D99)),
          _miniBar(t('مكتملة','Terminées','Completed'),s['completed'],s['rides_total'],green),
          _miniBar(t('ملغاة','Annulées','Cancelled'),s['cancelled'],s['rides_total'],red),
          _miniBar(t('إنهاء مبكر','Fin anticipée','Ended early'),s['ended_early'],s['rides_total'],const Color(0xFFAC6B37)),
        ]));
        Widget totals=_panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          _heading(t('التوفر والتقديرات','Disponibilité et estimations','Availability and estimates')),
          const SizedBox(height:20),
          Text(grouped(s['drivers_available']),style:const TextStyle(fontSize:30,fontWeight:FontWeight.w900,color:green)),
          Text(t('سائقون فعّلوا التوفر التجريبي','Chauffeurs avec disponibilité test activée','Drivers with test availability enabled'),style:const TextStyle(color:muted)),
          const Divider(height:35),
          Text('${grouped(s['completed_test_fare_dzd'])} DZD',textDirection:TextDirection.ltr,
            style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:ink)),
          const SizedBox(height:6),Text(t('مجموع تقديرات الطلبات المكتملة (الخدمتان) — ليس إيرادات حقيقية.',
            'Total des demandes terminées (deux services) — aucun revenu réel.',
            'Completed request estimates (both services), not actual revenue.'),style:const TextStyle(color:muted)),
        ]));
        if(!side)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[states,const SizedBox(height:14),totals]);
        return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:states),const SizedBox(width:14),Expanded(child:totals)]);
      }),
      const SizedBox(height:18),
      _serviceBreakdown(snapshot),
      const SizedBox(height:18),
      _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _heading(t('أحدث الطلبات','Demandes récentes','Recent requests'),action:TextButton(
          onPressed:()=>_navigate(AdminPage.rides),child:Text(t('عرض الرحلات','Voir les courses','View rides')))),
        const SizedBox(height:10),_ridesTable(snapshot.rides.take(8).toList(),compact:true),
      ])),
    ]);
  }
  Widget _searchField(String hint)=>SizedBox(width:300,child:TextField(
    key:ValueKey('search-${_page.name}'),controller:_search,onChanged:(_)=>setState((){}),
    decoration:InputDecoration(hintText:hint,prefixIcon:const Icon(Icons.search),
      isDense:true,suffixIcon:_search.text.isEmpty?null:IconButton(onPressed:()=>setState(()=>_search.clear()),icon:const Icon(Icons.close))),
  ));
  Widget _accounts(AdminSnapshot snapshot,bool driver) {
    final all=driver?snapshot.drivers:snapshot.riders;
    final q=_search.text.trim().toLowerCase();
    final list=all.where((a)=>(_enabledFilter==null||a.enabled==_enabledFilter)&&
      ('${a.name} ${a.id}').toLowerCase().contains(q)).toList();
    final total=snapshot.stats![driver?'drivers_total':'riders_total'];
    return _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _heading(t('حسابات الاختبار','Comptes de test','Test accounts'),action:
        FilledButton.icon(
          onPressed:_loading||_mutating||_dialogOpen?null:()=>_approve(driver),
          icon:const Icon(Icons.person_add_alt_1_outlined),
          label:Text(t('اعتماد حساب','Autoriser un compte','Approve account')),
        )),
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
        _searchField(t('بحث بالاسم أو المعرّف','Nom ou identifiant','Name or ID')),
        ChoiceChip(label:Text(t('الكل','Tous','All')),selected:_enabledFilter==null,onSelected:(_)=>setState(()=>_enabledFilter=null)),
        ChoiceChip(label:Text(t('معتمد','Autorisé','Approved')),selected:_enabledFilter==true,onSelected:(_)=>setState(()=>_enabledFilter=true)),
        ChoiceChip(label:Text(t('معطل','Désactivé','Disabled')),selected:_enabledFilter==false,onSelected:(_)=>setState(()=>_enabledFilter=false)),
      ]),
      const SizedBox(height:12),
      Text('${list.length} / ${all.length} · ${t('إجمالي الحسابات','Total des comptes','Total accounts')}: ${grouped(total)}',
        style:const TextStyle(color:muted)),
      const SizedBox(height:8),
      _table([
        _column(t('الاسم','Nom','Name')),_column(t('المعرّف','Identifiant','ID')),
        _column(t('الاعتماد','Autorisation','Approval')),_column(t('البريد المؤكد','E-mail confirmé','Email confirmed')),
        if(driver)_column(t('التوفر','Disponibilité','Availability')) else _column(t('الرحلات','Courses','Rides')),
        _column(t('تاريخ الإنشاء','Création','Created')),
        _column(t('الإجراءات','Actions','Actions')),
      ],list.map((a)=>DataRow(cells:[
        DataCell(Text(a.name.isEmpty?t('بدون اسم','Sans nom','Unnamed'):a.name)),
        DataCell(_id(a.id)),
        DataCell(_badge(a.enabled?t('معتمد','Autorisé','Approved'):t('معطل','Désactivé','Disabled'),a.enabled?green:red)),
        DataCell(_badge(a.confirmed?t('نعم','Oui','Yes'):t('لا','Non','No'),a.confirmed?green:orange)),
        if(driver)DataCell(_badge(!a.enabled?t('معطل','Désactivé','Disabled'):a.active==true?t('رحلة نشطة','Course active','Active ride'):
          a.available==true?t('متاح للتجربة','Disponible test','Test available'):t('غير متاح','Indisponible','Unavailable'),
          a.enabled&&(a.active==true||a.available==true)?green:muted))
        else DataCell(Text(grouped(a.rideCount??0))),
        DataCell(Text(dateText(a.createdAt),textDirection:TextDirection.ltr)),
        DataCell(Row(mainAxisSize:MainAxisSize.min,children:[
          TextButton(onPressed:()=>_accountDetails(a,driver),child:Text(t('عرض','Voir','View'))),
          const SizedBox(width:6),
          OutlinedButton(
            style:OutlinedButton.styleFrom(foregroundColor:a.enabled?red:green),
            onPressed:_loading||_mutating||_dialogOpen?null:()=>_confirmAccountChange(a,driver),
            child:Text(a.enabled?t('تعطيل','Désactiver','Disable'):t('إعادة تفعيل','Réactiver','Enable')),
          ),
        ])),
      ])).toList()),
      if(total>50)Padding(padding:const EdgeInsets.only(top:12),child:Text(t('تُعرض أحدث 50 حسابًا فقط؛ البحث في هذه الصفحة.',
        'Les 50 comptes les plus récents seulement ; recherche dans cette page.','Latest 50 accounts only; search within this page.'),style:const TextStyle(color:muted))),
    ]));
  }
  Widget _rides(AdminSnapshot snapshot,{bool parcels=false}) {
    final q=_search.text.trim().toLowerCase();
    final scoped=snapshot.rides.where((r)=>!r.isFood&&r.isParcel==parcels).toList();
    final list=scoped.where((r)=>(_rideFilter==null||r.state==_rideFilter)&&
      ('${r.id} ${r.riderId} ${r.driverId??''}').toLowerCase().contains(q)).toList();
    return _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _heading(parcels?t('سجل الطرود التجريبية','Historique colis test','Test parcel history'):t('سجل الرحلات التجريبية','Historique des courses test','Test ride history')),
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
        _searchField(t('بحث بمعرّف الرحلة أو الحساب','Identifiant course ou compte','Ride or account ID')),
        ChoiceChip(label:Text(t('الكل','Toutes','All')),selected:_rideFilter==null,onSelected:(_)=>setState(()=>_rideFilter=null)),
        for(final state in AdminRideState.values)
          ChoiceChip(label:Text(_stateName(state)),selected:_rideFilter==state,onSelected:(_)=>setState(()=>_rideFilter=state)),
      ]),
      const SizedBox(height:12),
      Text('${list.length} / ${scoped.length} · ${t('إجمالي كل الطلبات','Toutes les demandes','All requests')}: ${grouped(snapshot.stats!['rides_total'])}',
        style:const TextStyle(color:muted)),
      const SizedBox(height:8),_ridesTable(list),
      if(snapshot.stats!['rides_total']>50)Padding(padding:const EdgeInsets.only(top:12),
        child:Text(t('تُعرض أحدث 50 طلبًا من الخدمتين؛ البحث في هذه الصفحة.',
          'Les 50 demandes les plus récentes des deux services.',
          'Latest 50 requests across both services; search within this page.'),style:const TextStyle(color:muted))),
    ]));
  }
  void _dismissAdminDialog() {
    final dialogContext=_dialogContext;
    if(dialogContext!=null&&dialogContext.mounted&&ModalRoute.of(dialogContext)?.isCurrent==true) {
      Navigator.of(dialogContext).pop();
    }
  }
  Future<T?> _adminDialog<T>(WidgetBuilder builder) async {
    try {
      return await showDialog<T>(context:context,builder:(dialogContext){
        _dialogContext=dialogContext;
        return builder(dialogContext);
      });
    } finally {
      _dialogContext=null;
    }
  }
  String _roleName(String role)=>role=='driver'?t('السائق','Chauffeur','Driver'):t('الزبون','Passager','Rider');
  String _actionName(String action)=>switch(action){
    'approved'=>t('اعتماد حساب','Compte autorisé','Account approved'),
    'enabled'=>t('إعادة تفعيل','Réactivation','Account enabled'),
    'disabled'=>t('تعطيل الحساب','Désactivation','Account disabled'),
    'upload_allowed'=>t('السماح برفع النماذج','Dépôt autorisé','Uploads enabled'),
    'application_rejected'=>t('رفض طلب الاعتماد','Demande refusée','Application rejected'),
    _=>'—',
  };
  String _resultMessage(String result)=>switch(result){
    'approved'=>t('تم اعتماد الحساب التجريبي.','Compte test autorisé.','Test account approved.'),
    'enabled'=>t('تمت إعادة تفعيل الحساب.','Compte réactivé.','Account re-enabled.'),
    'disabled'=>t('تم تعطيل صلاحية الحساب التجريبية.','Accès test désactivé.','Test access disabled.'),
    'no_change'=>t('الحساب في الحالة المطلوبة بالفعل.','Le compte est déjà dans cet état.','Account already in the requested state.'),
    'has_open_ride'=>t('لا يمكن التعطيل الآن: توجد رحلة مفتوحة. أنهِ الرحلة أو ألغها أولًا.','Désactivation impossible : une course est ouverte. Terminez-la ou annulez-la.','Cannot disable: an open ride exists. Finish or cancel it first.'),
    'account_not_confirmed'=>t('أكد البريد الإلكتروني للحساب في Supabase أولًا.','Confirmez d’abord l’e-mail du compte dans Supabase.','Confirm the account email in Supabase first.'),
    'account_not_found'=>t('لم يُعثر على حساب بهذا المعرّف.','Aucun compte ne correspond à cet identifiant.','No account found with that ID.'),
    'role_conflict'=>t('الحساب مرتبط بدور آخر أو بحساب مدير. استخدم حسابًا مستقلًا.','Le compte est lié à un autre rôle ou à un admin. Utilisez un compte distinct.','This account has another role or is an admin. Use a separate account.'),
    'already_registered'=>t('الحساب موجود بالفعل. استخدم إعادة التفعيل إن كان معطلًا.','Compte déjà enregistré. Réactivez-le s’il est désactivé.','Account already registered. Enable it if disabled.'),
    'use_application_review'=>t('هذا الحساب لديه طلب اعتماد. استخدم صفحة طلبات السائقين.','Ce compte a une demande. Utilisez la page des demandes.','This account has an application. Use the Applications page.'),
    'not_registered'=>t('الحساب غير موجود في قائمة هذا الدور.','Compte absent de cette liste.','Account is not registered for this role.'),
    'not_approved'=>t('لم تعد لديك صلاحية الإدارة.','Autorisation admin indisponible.','Admin access is no longer approved.'),
    _=>t('لم يؤكد الخادم العملية. حدّث البيانات.','Opération non confirmée. Actualisez les données.','Operation not confirmed. Refresh the data.'),
  };
  Future<void> _manage(String id,bool driver,String action) async {
    if(!mounted||_loading||_mutating||_snapshot?.approved!=true||!_foreground)return;
    setState((){_mutating=true;_notice=null;});
    try {
      final result=await (widget.manageAccount??const AdminApi().manage)(id,driver?'driver':'rider',action);
      if(!mounted)return;
      if(_foreground)setState((){
        _notice=_resultMessage(result);
        _noticeError=!['approved','enabled','disabled','no_change'].contains(result);
        if(result=='not_approved')_snapshot=null;
      });
      await _refresh();
    } catch (_) {
      if(!mounted)return;
      if(_foreground)setState((){
        _notice=t('تعذر تأكيد العملية. قد تكون تمت؛ يتم تحديث البيانات قبل إعادة المحاولة.','Opération non confirmée. Elle a pu réussir ; actualisation avant de réessayer.','Operation unconfirmed. It may have succeeded; refreshing before retry.');
        _noticeError=true;
      });
      await _refresh();
    } finally {
      if(mounted)setState(()=>_mutating=false);
    }
  }
  Future<void> _confirmAccountChange(AdminAccount account,bool driver) async {
    if(_loading||_mutating||_dialogOpen||_snapshot?.approved!=true)return;
    _dialogOpen=true;
    final enable=!account.enabled;
    bool? ok;
    try {
      ok=await _adminDialog<bool>((context)=>AlertDialog(
        title:Text(enable?t('إعادة تفعيل الحساب؟','Réactiver le compte ?','Enable account?'):
          t('تعطيل صلاحية الحساب؟','Désactiver l’accès ?','Disable test access?')),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(account.name.isNotEmpty?account.name:_roleName(driver?'driver':'rider'),style:const TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:5),SelectableText(account.id,textDirection:TextDirection.ltr),
          const SizedBox(height:12),
          Text(enable
            ?t('سيُعاد السماح بالاختبار. على السائق تفعيل توفره يدويًا.','L’accès test sera rétabli. Le chauffeur devra activer sa disponibilité.','Test access will be restored. A driver must manually enable availability.')
            :t('سيتم إيقاف صلاحية الاختبار دون حذف حساب الدخول أو سجل الرحلات. إذا توجد رحلة مفتوحة سيرفض الخادم العملية.',
              'L’accès test sera désactivé sans supprimer le compte ni son historique. Une course ouverte bloquera l’opération.',
              'Test access will stop without deleting the login or history. An open ride will block this action.')),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(t('تراجع','Retour','Go back'))),
          FilledButton(style:FilledButton.styleFrom(backgroundColor:enable?green:red,foregroundColor:Colors.white),
            onPressed:()=>Navigator.pop(context,true),child:Text(t('تأكيد','Confirmer','Confirm'))),
        ],
      ));
    } finally {_dialogOpen=false;}
    if(mounted&&ok==true)await _manage(account.id,driver,enable?'enable':'disable');
  }
  Future<void> _approve(bool driver) async {
    if(_loading||_mutating||_dialogOpen||_snapshot?.approved!=true)return;
    _dialogOpen=true;
    String? id;
    var input='';
    final validId=RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    try {
      id=await _adminDialog<String>((context)=>StatefulBuilder(builder:(context,dialogSet)=>AlertDialog(
        title:Text(driver?t('اعتماد سائق تجريبي','Autoriser un chauffeur test','Approve test driver'):
          t('اعتماد زبون تجريبي','Autoriser un passager test','Approve test rider')),
        content:SizedBox(width:430,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(t('أنشئ أولًا حسابًا مستقلاً ومؤكد البريد في Supabase Authentication، ثم الصق User UID الخاص به. سيتم منحه صلاحية الاختبار فقط.',
            'Créez d’abord un compte distinct avec e-mail confirmé dans Supabase Authentication, puis collez son User UID. Accès test uniquement.',
            'First create a separate email-confirmed account in Supabase Authentication, then paste its User UID. Test access only.')),
          const SizedBox(height:14),
          TextField(autofocus:true,textDirection:TextDirection.ltr,onChanged:(value)=>dialogSet(()=>input=value.trim()),
            decoration:const InputDecoration(labelText:'User UID',hintText:'UUID')),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('تراجع','Retour','Go back'))),
          FilledButton(onPressed:validId.hasMatch(input)?()=>Navigator.pop(context,input):null,
            child:Text(t('تأكيد الاعتماد','Confirmer','Confirm approval'))),
        ],
      )));
    } finally {_dialogOpen=false;}
    if(mounted&&id!=null)await _manage(id,driver,'approve');
  }
  Widget _detail(String label,String value,{bool ltr=false})=>Padding(padding:const EdgeInsets.only(top:12),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(color:muted,fontSize:12)),
      SelectableText(value,textDirection:ltr?TextDirection.ltr:null,style:const TextStyle(color:ink,fontWeight:FontWeight.w600)),
    ]));
  Future<void> _accountDetails(AdminAccount account,bool driver) async { await _adminDialog<void>((context)=>AlertDialog(
    title:Text(t('تفاصيل الحساب','Détails du compte','Account details')),
    content:SizedBox(width:400,child:SingleChildScrollView(child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _detail(t('الاسم','Nom','Name'),account.name.isEmpty?t('بدون اسم','Sans nom','Unnamed'):account.name),
        _detail('User UID',account.id,ltr:true),
        _detail(t('الدور','Rôle','Role'),_roleName(driver?'driver':'rider')),
        _detail(t('الاعتماد','Autorisation','Approval'),account.enabled?t('معتمد','Autorisé','Approved'):t('معطل','Désactivé','Disabled')),
        _detail(t('البريد المؤكد','E-mail confirmé','Email confirmed'),account.confirmed?t('نعم','Oui','Yes'):t('لا','Non','No')),
        _detail(t('تاريخ الإنشاء','Création','Created'),dateText(account.createdAt),ltr:true),
        if(driver)_detail(t('رحلة نشطة','Course active','Active ride'),account.active==true?t('نعم','Oui','Yes'):t('لا','Non','No'))
        else _detail(t('الرحلات','Courses','Rides'),grouped(account.rideCount??0),ltr:true),
      ],
    ))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إغلاق','Fermer','Close')))],
  )); }
  Future<void> _rideDetails(AdminRide ride) async { await _adminDialog<void>((context)=>AlertDialog(
    title:Text(ride.isFood?t('تفاصيل توصيل الطعام','Détails livraison repas','Food delivery details'):ride.isParcel?t('تفاصيل الطرد','Détails colis','Parcel details'):t('تفاصيل الرحلة','Détails de la course','Ride details')),
    content:SizedBox(width:410,child:SingleChildScrollView(child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _detail(t('معرّف الطلب','Identifiant demande','Request ID'),ride.id,ltr:true),
        if(ride.isParcel)_detail(t('وزن الطرد','Poids du colis','Parcel weight'),ride.parcelWeightG==null?t('غير مسجل (طلب قديم)','Non enregistré (ancien colis)','Not recorded (legacy parcel)'):formatParcelWeight(ride.parcelWeightG!)),
        _detail(t('معرّف الزبون','Identifiant passager','Rider ID'),ride.riderId,ltr:true),
        _detail(t('معرّف السائق','Identifiant chauffeur','Driver ID'),ride.driverId??'—',ltr:true),
        _detail(t('الحالة','Statut','Status'),_stateName(ride.state)),
        _detail(t('المسافة / المدة','Distance / durée','Distance / duration'),'${(ride.distance/1000).toStringAsFixed(1)} km · ${(ride.duration/60).ceil()} min',ltr:true),
        _detail(t('السعر التقديري','Prix estimé','Estimated fare'),'${grouped(ride.fare)} DZD',ltr:true),
        if(ride.pricingVersionId!=null)_detail(t('نسخة التعريفة','Version tarif','Tariff version'),ride.pricingVersionId!,ltr:true),
        if(ride.commissionDzd!=null && ride.driverNetDzd!=null &&
          ride.state!=AdminRideState.cancelled && ride.state!=AdminRideState.endedEarly)...[
          _detail(t('العمولة المقدرة','Commission estimée','Estimated commission'),'${ride.commissionDzd} DZD',ltr:true),
          _detail(t('حصة السائق المقدرة','Part chauffeur estimée','Estimated driver share'),'${ride.driverNetDzd} DZD',ltr:true),
        ],
        if(ride.closeReason!=null)_detail(t('سبب الإغلاق','Motif de clôture','Closure reason'),'${_actor(ride.closedBy)} · ${_reason(ride.closeReason)}'),
        _detail(t('التاريخ','Date','Date'),dateText(ride.createdAt),ltr:true),
      ],
    ))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إغلاق','Fermer','Close')))],
  )); }
  Widget _audit(AdminSnapshot snapshot) {
    final q=_search.text.trim().toLowerCase();
    final entries=snapshot.audit.where((a)=>('${a.adminId} ${a.targetId}').toLowerCase().contains(q)).toList();
    return _panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      _heading(t('عمليات المدير الناجحة','Opérations admin réussies','Successful admin actions')),
      const SizedBox(height:12),
      Align(alignment:AlignmentDirectional.centerStart,child:_searchField(t('بحث بمعرّف الحساب أو المدير','Identifiant compte ou admin','Account or admin ID'))),
      const SizedBox(height:12),
      _table([
        _column(t('العملية','Action','Action')),_column(t('دور الحساب','Rôle','Role')),
        _column(t('الحساب','Compte','Account')),_column(t('المدير','Admin','Admin')),_column(t('التاريخ','Date','Date')),
      ],entries.map((entry)=>DataRow(cells:[
        DataCell(_badge(_actionName(entry.action),entry.action=='disabled'?red:green)),
        DataCell(Text(_roleName(entry.role))),DataCell(_id(entry.targetId)),DataCell(_id(entry.adminId)),
        DataCell(Text(dateText(entry.createdAt),textDirection:TextDirection.ltr)),
      ])).toList()),
      const SizedBox(height:10),
      Text(t('أحدث 50 عملية ناجحة؛ لا يمكن حذفها من لوحة المدير.',
        'Les 50 dernières opérations réussies ; suppression impossible depuis le tableau de bord.',
        'Latest 50 successful changes; cannot be deleted from the dashboard.'),style:const TextStyle(color:muted)),
    ]));
  }
  Widget _blocked(AdminSnapshot? snapshot)=>Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:510),
    child:_panel(Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Icon(_failed||_logoutFailed?Icons.cloud_off_outlined:Icons.lock_outline,color:green,size:42),
      const SizedBox(height:16),
      Text(_logoutFailed?t('تعذر تسجيل الخروج','Déconnexion impossible','Sign out failed'):
        _signingOut?t('جاري الخروج…','Déconnexion…','Signing out…'):
        _failed?t('تعذر التحقق من الصلاحيات','Vérification impossible','Unable to verify access'):
        snapshot?.approved==false?t('حساب غير معتمد للإدارة','Compte non autorisé','Admin access not approved'):
        t('جاري التحقق من الصلاحيات…','Vérification des droits…','Checking access…'),
        textAlign:TextAlign.center,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800,color:ink)),
      const SizedBox(height:10),
      if(snapshot?.approved==false)Text(t('يلزم حساب مدير مؤكد ومستقل، مضاف إلى admin_test_access. لا تستخدم حساب الزبون أو السائق.',
        'Un compte administrateur confirmé et distinct doit être ajouté à admin_test_access.',
        'A separate confirmed admin account must be added to admin_test_access.'),textAlign:TextAlign.center,style:const TextStyle(color:muted))
      else if(_failed)Text(t('تحقق من الاتصال ومن تنفيذ SQL 0009. لا تظهر بيانات دون التحقق من الصلاحية.',
        'Vérifiez la connexion et la migration SQL 0009. Aucune donnée sans autorisation.',
        'Check connectivity and SQL 0009. No data is shown without verified access.'),textAlign:TextAlign.center,style:const TextStyle(color:muted)),
      const SizedBox(height:16),
      if(_loading||_signingOut)const LinearProgressIndicator()
      else if(!_logoutFailed)FilledButton(onPressed:_refresh,child:Text(t('إعادة التحقق','Vérifier à nouveau','Check again'))),
      if(!_signingOut)TextButton(onPressed:_logout,child:Text(t('خروج','Déconnexion','Sign out'))),
    ]))));
  @override
  Widget build(BuildContext context) {
    final snapshot=_snapshot;
    final approved=snapshot?.approved==true;
    return LayoutBuilder(builder:(context,constraints){
      final desktop=constraints.maxWidth>=960;
      return Scaffold(
        drawer:!desktop&&approved?Drawer(width:244,child:_navigation(drawer:true)):null,
        appBar:AppBar(
          automaticallyImplyLeading:!desktop&&approved,
          backgroundColor:Colors.white,surfaceTintColor:Colors.white,
          title:Text(approved?_pageName(_page):'Deligo Admin',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900,color:ink)),
          actions:[
            if(approved&&widget.loadSnapshot==null)NotificationBell(role:'admin',language:widget.language),
            if(widget.loadSnapshot==null)DeligoAccountButton(language:widget.language),
            if(approved)IconButton(tooltip:t('تحديث البيانات','Actualiser','Refresh'),onPressed:_loading||_mutating?null:_refresh,icon:const Icon(Icons.refresh,color:green)),
            LanguageMenu(language:widget.language,onLanguage:widget.onLanguage),
            IconButton(tooltip:t('خروج','Déconnexion','Sign out'),onPressed:_signingOut||_mutating?null:_logout,icon:const Icon(Icons.logout,color:green)),
            const SizedBox(width:8),
          ],
        ),
        body:SafeArea(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(desktop&&approved)_navigation(drawer:false),
          Expanded(child:Column(children:[
            if((_loading||_mutating)&&approved)const LinearProgressIndicator(minHeight:3),
            Expanded(child:Scrollbar(controller:_scroll,thumbVisibility:true,interactive:true,
              child:SingleChildScrollView(controller:_scroll,padding:const EdgeInsets.all(20),
                child:!approved?_blocked(snapshot):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  Row(children:[
                    Expanded(child:Text(_lastUpdate==null?'':t('آخر تحديث: ','Dernière actualisation : ','Last updated: ')+dateText(_lastUpdate!),style:const TextStyle(color:muted,fontSize:12))),
                    _badge(t('بيئة تجريبية','Environnement test','Test environment'),green),
                  ]),
                  const SizedBox(height:18),
                  if(_notice!=null) ...[
                    _panel(Row(children:[
                      Icon(_noticeError?Icons.info_outline:Icons.check_circle_outline,color:_noticeError?red:green),
                      const SizedBox(width:8),
                      Expanded(child:Text(_notice!,style:TextStyle(color:_noticeError?red:green,fontWeight:FontWeight.w600))),
                      IconButton(onPressed:()=>setState(()=>_notice=null),icon:const Icon(Icons.close,size:19)),
                    ]),padding:const EdgeInsets.symmetric(horizontal:14,vertical:6)),
                    const SizedBox(height:12),
                  ],
                  switch(_page){
                    AdminPage.overview=>_overview(snapshot!),
                    AdminPage.riders=>_accounts(snapshot!,false),
                    AdminPage.drivers=>widget.loadSnapshot!=null?_accounts(snapshot!,true):DriverDirectoryPanel(
                      language:widget.language,refreshVersion:_lastUpdate,busy:_loading||_mutating||_dialogOpen,
                      onApprove:()=>_approve(true),onManage:(account)=>_confirmAccountChange(account,true),
                      onApplications:()=>_navigate(AdminPage.applications)),
                    AdminPage.applications=>DriverApplicationsPanel(language:widget.language,refreshVersion:_lastUpdate,onChanged:_refresh),
                    AdminPage.rides=>_rides(snapshot!),
                    AdminPage.parcels=>_rides(snapshot!,parcels:true),
                    AdminPage.pricing=>PricingPanel(key:const ValueKey('ride-pricing'),language:widget.language,refreshVersion:_lastUpdate,onChanged:_refresh),
                    AdminPage.parcelPricing=>PricingPanel(key:const ValueKey('parcel-pricing'),parcel:true,language:widget.language,refreshVersion:_lastUpdate,onChanged:_refresh),
                    AdminPage.dispatch=>DispatchSettings(language:widget.language),
                    AdminPage.support=>AdminSupportPanel(language:widget.language),
                    AdminPage.finance=>TestLedgerPanel(language:widget.language,admin:true),
                    AdminPage.partners=>PartnerAdminPanel(language:widget.language),
                    AdminPage.special=>SpecialAdminPanel(language:widget.language),
                    AdminPage.fleet=>VehicleAdminPanel(language:widget.language),
                    AdminPage.release=>ReleaseSettingsPanel(language:widget.language),
                    AdminPage.audit=>_audit(snapshot!),
                    AdminPage.foodOrders=>FoodOrdersPage(language:widget.language,role:'admin',embedded:true),
                    AdminPage.platform=>DeligoPlatformOverview(language:widget.language,admin:true),
                  },
                ]),
              ),
            )),
          ])),
        ])),
      );
    });
  }
}
