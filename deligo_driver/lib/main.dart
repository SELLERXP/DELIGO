import 'flow_map_preview.dart';
import 'app_updates.dart';
import 'dart:async';
import 'parcel_weight.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'release_common.dart';
import 'release_account.dart';
import 'special_services.dart';
import 'auth_gate.dart';
import 'driver_api.dart';
import 'dispatch_location.dart';
import 'driver_contact.dart';
import 'driver_details.dart';
import 'deligo_design.dart';
import 'deligo_premium.dart';
import 'map_appearance.dart';
import 'special_inbox.dart';
import 'driver_vehicle_page.dart';
import 'pickup_pin.dart';
import 'navigation_buttons.dart';
import 'support_center.dart';
import 'test_ledger.dart';
import 'trip_chat.dart';
import 'driver_tracking_panel.dart';
import 'ride_close_dialog.dart';
import 'driver_application.dart';
import 'driver_market_home.dart';

import 'notification_bell.dart';
import 'push_test.dart';

const _green = deligoGreen;
const _ink = deligoInk;
// The scaffold background is supplied by deligoTheme.
const _muted = Color(0xFF52645E);
const _line = Color(0xFFDFE8E2);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  deligoSelectedMapStyle.value=DeligoMapStyle.dark;
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      !key.trim().startsWith('sb_publishable_')) {
    runApp(const DriverSetupError());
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
    await Supabase.initialize(url: url.trim(), publishableKey: key.trim(),authOptions:const FlutterAuthClientOptions(authFlowType:AuthFlowType.pkce)).timeout(const Duration(seconds:25));
    runApp(const DeligoDriverApp());
  } catch (_) {
    runApp(const DriverSetupError());
  }
}

class DriverSetupError extends StatelessWidget {
  const DriverSetupError({super.key});
  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('تعذر إعداد Supabase. أعد تشغيل تطبيق السائق باستخدام رابط المشروع ومفتاح Publishable Key.'),
            ),
          ),
        ),
      ),
    );
  }
}

class DeligoDriverApp extends StatelessWidget {
  const DeligoDriverApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Deligo Driver',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
      theme: deligoTheme(driver:true),
      home: DriverAuthGate(signedInBuilder: (_, language) => DriverHome(initialLanguage: language)),
    );
  }
}

class DriverHome extends StatefulWidget {
  const DriverHome({super.key, required this.initialLanguage});
  final int initialLanguage;
  @override
  State<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends State<DriverHome> with WidgetsBindingObserver {
  final _api = const DriverApi();
  final _scroll = ScrollController();
  late int _language = widget.initialLanguage;
  late final Timer _poll;
  DriverSnapshot? _snapshot;
  bool _busy = false;
  bool _pinPrompt = false;
  bool _failed = false;
  String? _message;
  bool _closeDialogOpen = false;
  bool _foreground = true;
  bool _loggingOut = false;
  final _dismissedOffers=<String>{};
  int _driverTab=0;
  bool _hasNewWork(DriverSnapshot next){
    final old=_snapshot;
    return (next.active!=null&&next.active?.id!=old?.active?.id)||
      next.offers.any((offer)=>!(old?.offers.any((r)=>r.id==offer.id)??false));
  }
  Future<void> _vehiclePage()=>Navigator.of(context).push<void>(MaterialPageRoute<void>(builder:(_)=>DriverVehiclePage(language:_language)));
  Future<void> _servicesPage([String? code])=>Navigator.of(context).push<void>(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'driver',initialCode:code)));
  void _accountPage()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeligoAccountPage(language:_language)));

  int? _estimatedEarnings;
  DateTime? _earningsChecked;
  bool _earningsLoading=false;

  Future<void> _refreshEarnings() async {
    final now=DateTime.now();
    if(_earningsLoading||(_earningsChecked!=null&&now.difference(_earningsChecked!)<const Duration(seconds:45)))return;
    final client=Supabase.instance.client;
    final owner=client.auth.currentUser?.id;
    if(owner==null)return;
    _earningsChecked=now;
    _earningsLoading=true;
    try{
      final value=await client.rpc('deligo_driver_test_earnings',params:{'p_days':1}).timeout(const Duration(seconds:12));
      if(!mounted||client.auth.currentUser?.id!=owner)return;
      final net=value is Map&&value['approved']==true?value['net']:null;
      setState(()=>_estimatedEarnings=net is num&&net.isFinite&&net>=0?net.round():null);
    }catch(_){if(mounted&&client.auth.currentUser?.id==owner)setState(()=>_estimatedEarnings=null);}
    finally{_earningsLoading=false;}
  }

  void _openEarnings()=>setState(()=>_driverTab=2);


  String tr(String ar, String fr, String en) => [ar, fr, en][_language];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground=WidgetsBinding.instance.lifecycleState==null||WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    _refresh();
    // This is a test availability flag, not GPS/live driver presence.
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _foreground && !_loggingOut && !_busy && !_closeDialogOpen && (_snapshot?.available == true || _snapshot?.active != null || _failed)) {
        _refresh(quiet: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    _foreground=state==AppLifecycleState.resumed;
    if(_foreground&&mounted&&!_loggingOut)unawaited(_refresh(quiet:true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool quiet = false}) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _failed = false; if (!quiet) _message = null; });
    try {
      final result = await _api.snapshot();
      if (!mounted) return;
      setState(() {
        if(_hasNewWork(result))_driverTab=1;
        _snapshot = result;
        _dismissedOffers.removeWhere((id)=>!result.offers.any((offer)=>offer.id==id));
        if(!result.approved)_estimatedEarnings=null;
      });
      if(result.approved)unawaited(_refreshEarnings());
    } catch (_) {
      if (mounted) setState(() { _snapshot = null; _failed = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mutate(Future<String> Function() action) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _failed = false; _message = null; });
    try {
      final result = await action();
      if (!mounted) return;
      final next = await _api.snapshot();
      if (!mounted) return;
      setState(() { if(_hasNewWork(next)||next.active!=null)_driverTab=1; _snapshot = next; _message = result; _dismissedOffers.removeWhere((id)=>!next.offers.any((offer)=>offer.id==id)); });
      if(next.approved){_earningsChecked=null;unawaited(_refreshEarnings());}
    } catch (_) {
      // The operation may already have succeeded on the server.
      // Never imply that it failed or create a second assignment.
      if (mounted) setState(() { _snapshot = null; _failed = true; _message = 'unknown'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageText(String code) {
    switch (code) {
      case 'accepted':
        return tr('تم قبول الرحلة التجريبية.', 'Course de test acceptée.', 'Test ride accepted.');
      case 'released':
        return tr('تم إلغاء قبولك وإعادة الطلب إلى القائمة.', 'Acceptation annulée, demande remise en liste.', 'Acceptance cancelled; request returned to offers.');
      case 'test_cancelled':
        return tr('تم إلغاء الرحلة.', 'Course annulée.', 'Ride cancelled.');
      case 'test_ended_early':
        return tr('تم إنهاء الرحلة مبكرًا.', 'Course terminée par anticipation.', 'Ride ended early.');
      case 'stage_changed':
        return tr('تغيرت حالة الرحلة. تحقق منها قبل محاولة جديدة.', 'Statut modifié. Vérifiez avant de réessayer.', 'Ride status changed. Review before retrying.');
      case 'stage_updated':
        return tr('تم تحديث حالة الرحلة التجريبية.', 'Étape de test mise à jour.', 'Test ride stage updated.');
      case 'pin_required':
        return tr('أدخل رمز الزبون عند بدء الرحلة.','Saisissez le code du passager.','Enter the rider PIN.');
      case 'pin_wrong':
        return tr('الرمز غير صحيح.','Code incorrect.','Incorrect PIN.');
      case 'pin_locked':
        return tr('انتظر دقيقتين قبل إعادة المحاولة.','Réessayez dans deux minutes.','Retry in two minutes.');
      case 'invalid_transition':
        return tr('هذه المرحلة غير متاحة الآن. تم تحديث الرحلة.', 'Étape non disponible. Course actualisée.', 'Stage not available. Ride refreshed.');
      case 'updated':
        return tr('تم تحديث حالة التوفر.', 'Disponibilité mise à jour.', 'Availability updated.');
      case 'not_approved':
        return tr('حساب السائق غير معتمد.', 'Compte chauffeur non autorisé.', 'Driver account not approved.');
      case 'not_available':
        return tr('فعّل التوفر أولًا.', 'Activez votre disponibilité.', 'Enable availability first.');
      case 'has_active':
        return tr('لديك رحلة تجريبية مقبولة بالفعل.', 'Vous avez déjà une course de test.', 'You already have an active test ride.');
      case 'location_required':
        return tr('فعّل مشاركة الموقع للبحث أولًا.', 'Activez la recherche par position.', 'Enable location matching first.');
      case 'out_of_range':
        return tr('الطلب خارج نطاق البحث الحالي.', 'Demande hors du rayon actuel.', 'Request outside the current search radius.');
      case 'unavailable':
        return tr('الطلب لم يعد متاحًا. تم تحديث القائمة.', 'Demande indisponible. Liste actualisée.', 'Ride no longer available. List refreshed.');
      default:
        return tr('لا يمكن تأكيد العملية. حدّث البيانات.', 'Impossible de confirmer. Actualisez les données.', 'Cannot confirm the operation. Refresh.');
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() { _busy = true; _loggingOut=true; });
    try {
      if (_snapshot?.approved == true) {
        try { await _api.setAvailable(false); } catch (_) { /* best effort */ }
      }
      await DeligoPush.beforeSignOut('driver');
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      if (mounted) setState(() { _snapshot = null; _failed = true; });
    } finally {
      if (mounted) setState(() { _busy = false; _loggingOut=false; });
    }
  }

  Future<void> _confirmAccept(TestRide ride) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: _language == 0 ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(ride.isFood?tr('قبول توصيل الطعام؟','Accepter la livraison repas ?','Accept food delivery?'):ride.isParcel?tr('قبول توصيل الطرد؟','Accepter le colis ?','Accept parcel delivery?'):tr('قبول الرحلة التجريبية؟', 'Accepter la course de test ?', 'Accept the test ride?')),
          content: Text(tr('هذا اختبار فقط، لا يتضمن نقلًا أو دفعًا حقيقيًا.', 'Test uniquement, sans transport ni paiement réel.', 'Test only, no real transport or payment.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('تراجع', 'Retour', 'Go back'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('تأكيد', 'Confirmer', 'Confirm'))),
          ],
        ),
      ),
    );
    if (mounted && confirmed == true) await _mutate(() => _api.accept(ride.id));
  }

  Future<void> _confirmClose(TestRide ride) async {
    if (_busy || _closeDialogOpen || ride.stage.next == null || ride.assignmentId == null) return;
    _closeDialogOpen = true;
    final early = ride.stage == DriverRideStage.inProgress;
    String? reason;
    try {
      reason = await confirmTestRideClose(context, language: _language, driver: true, early: early);
    } finally {
      _closeDialogOpen = false;
    }
    if (!mounted || reason == null) return;
    final selected = reason;
    await _mutate(() => _api.close(ride, selected, early: early));
  }

  String _stageTitle(DriverRideStage stage,{bool parcel=false,bool food=false}) => (parcel||food)? switch(stage){
    DriverRideStage.offered=>food?tr('طلب توصيل طعام','Livraison repas','Food delivery'):tr('طلب توصيل طرد','Demande de colis','Parcel request'),
    DriverRideStage.accepted=>tr('توصيل مقبول','Livraison acceptée','Delivery accepted'),
    DriverRideStage.arrived=>food?tr('وصلت إلى المطعم','Arrivé au restaurant','At restaurant'):tr('وصلت لاستلام الطرد','Arrivé pour collecte','At parcel pickup'),
    DriverRideStage.inProgress=>food?tr('الطعام في الطريق','Repas en route','Food on the way'):tr('الطرد في الطريق','Colis en route','Parcel in transit'),
    DriverRideStage.completed=>food?tr('تم توصيل الطعام تجريبيًا','Repas livré (test)','Food delivered (test)'):tr('تم تسليم الطرد تجريبيًا','Colis livré (test)','Parcel delivered (test)'),
    DriverRideStage.released=>tr('أُلغي قبول التوصيل','Acceptation annulée','Delivery released'),
    DriverRideStage.cancelled=>tr('توصيل ملغى','Livraison annulée','Delivery cancelled'),
    DriverRideStage.endedEarly=>tr('توصيل منتهٍ دون تسليم','Livraison interrompue','Delivery ended without handoff'),
  }:switch (stage) {
    DriverRideStage.offered => tr('طلب رحلة تجريبي', 'Demande de test', 'Test ride request'),
    DriverRideStage.accepted => tr('رحلة مقبولة', 'Course acceptée', 'Accepted ride'),
    DriverRideStage.arrived => tr('وصلت إلى نقطة الانطلاق', 'Arrivé au départ', 'Arrived at pickup'),
    DriverRideStage.inProgress => tr('الرحلة جارية', 'Course en cours', 'Ride in progress'),
    DriverRideStage.completed => tr('رحلة مكتملة', 'Course terminée', 'Completed ride'),
    DriverRideStage.released => tr('تم إلغاء القبول', 'Acceptation annulée', 'Acceptance cancelled'),
    DriverRideStage.cancelled => tr('رحلة ملغاة', 'Course annulée', 'Cancelled ride'),
    DriverRideStage.endedEarly => tr('رحلة منتهية مبكرًا', 'Course terminée par anticipation', 'Ride ended early'),
  };

  String _advanceLabel(DriverRideStage next,{bool parcel=false,bool food=false}) => (parcel||food)?switch(next){
    DriverRideStage.arrived=>tr('وصلت لمكان الاستلام','Arrivé au point de collecte','Arrived at pickup'),
    DriverRideStage.inProgress=>food?tr('تأكيد استلام الطعام','Confirmer collecte repas','Confirm food pickup'):tr('تأكيد استلام الطرد','Confirmer la collecte','Confirm parcel pickup'),
    DriverRideStage.completed=>tr('تأكيد التسليم التجريبي','Confirmer la livraison test','Confirm test delivery'),
    _=>tr('تحديث الحالة','Mettre à jour','Update status'),
  }:switch (next) {
    DriverRideStage.arrived => tr('وصلت إلى نقطة الانطلاق', 'Je suis arrivé', 'I have arrived'),
    DriverRideStage.inProgress => tr('بدء الرحلة التجريبية', 'Démarrer la course test', 'Start test ride'),
    DriverRideStage.completed => tr('إنهاء الرحلة التجريبية', 'Terminer la course test', 'Finish test ride'),
    _ => tr('تحديث الحالة', 'Mettre à jour', 'Update status'),
  };

  IconData _advanceIcon(DriverRideStage next) => switch (next) {
    DriverRideStage.arrived => Icons.location_on_outlined,
    DriverRideStage.inProgress => Icons.play_arrow_rounded,
    DriverRideStage.completed => Icons.flag_rounded,
    _ => Icons.check_rounded,
  };

  Future<void> _confirmAdvance(TestRide ride) async {
    final next = ride.stage.next;
    if (next == null || _busy || _pinPrompt) return;
    if(next==DriverRideStage.inProgress && ride.assignmentId!=null){
      final owner=Supabase.instance.client.auth.currentUser?.id;
      _pinPrompt=true;
      try{
        final pin=await askStartPin(context,ride.assignmentId!,_language);
        if(!mounted||pin==null||owner==null||owner!=Supabase.instance.client.auth.currentUser?.id)return;
        await _mutate(() async {
          final result=await Supabase.instance.client.rpc('deligo_driver_start_with_pin',
            params:{'p_assignment':ride.assignmentId,'p_pin':pin.isEmpty?null:pin}).timeout(const Duration(seconds:15));
          if(result is! String)throw const FormatException('start result');
          return result;
        });
      }finally{_pinPrompt=false;}
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: _language == 0 ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(_advanceLabel(next,parcel:ride.isParcel,food:ride.isFood)),
          content: Text(tr(
            'تغيير حالة الرحلة للتجربة فقط. لا يوجد تحقق GPS أو دفع حقيقي.',
            'Changement de statut pour test uniquement. Sans validation GPS ni paiement réel.',
            'Test status update only. No GPS verification or real payment.',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false),
              child: Text(tr('إلغاء', 'Annuler', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(context, true),
              child: Text(tr('تأكيد', 'Confirmer', 'Confirm'))),
          ],
        ),
      ),
    );
    if (mounted && confirmed == true) {
      await _mutate(() => _api.advance(ride.id, next));
    }
  }

  Widget _panel(Widget child, {Color color = Colors.white}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _line)),
    child: child,
  );

  Widget _sectionTitle(String title) => Text(title,
    style: const TextStyle(fontSize: 22, color: _ink, fontWeight: FontWeight.w800));

  Widget _metric(IconData icon, String label, String value,{bool dark=false}) => Container(
    constraints: const BoxConstraints(minWidth: 96),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 20, color: dark?deligoEmerald:_green),
      const SizedBox(height: 6),
      Text(label, style: TextStyle(fontSize: 12, color: dark?const Color(0xFFCAD5E3):_muted)),
      Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: dark?Colors.white:_ink)),
    ]),
  );

  Widget _compactRequest(TestRide ride)=>Card(
    key:ValueKey('driver-card-${ride.assignmentId??ride.id}'),
    margin:EdgeInsets.zero,
    child:ExpansionTile(
      key:PageStorageKey('request-${ride.assignmentId??ride.id}'),
      leading:Icon(ride.isFood?Icons.restaurant:ride.isParcel?Icons.inventory_2_outlined:Icons.directions_car_outlined,color:_green),
      title:Text(_stageTitle(ride.stage,parcel:ride.isParcel,food:ride.isFood),
        style:const TextStyle(fontWeight:FontWeight.w800)),
      subtitle:Text([
        '${ride.fareDzd} DZD',
        '${(ride.distanceMeters/1000).toStringAsFixed(1)} km',
        if(ride.pickupDistanceKm!=null)tr('الانطلاق ~${ride.pickupDistanceKm} كم','Départ ~${ride.pickupDistanceKm} km','Pickup ~${ride.pickupDistanceKm} km'),
      ].join(' · '),maxLines:2,overflow:TextOverflow.ellipsis),
      children:[_rideCard(ride)],
    ),
  );

  Widget _rideCard(TestRide ride, {bool active = false}) {
    final terminal = ride.stage.isTerminal;
    final completed = ride.stage == DriverRideStage.completed;
    final next = ride.stage.next;
    final minutes = (ride.durationSeconds / 60).ceil();
    final shortId = ride.id.length > 8 ? ride.id.substring(0, 8) : ride.id;
    final foreground=active?Colors.white:_ink;
    final secondary=active?const Color(0xFFCAD5E3):_muted;
    final accent=active?deligoEmerald:_green;
    Widget metric(IconData i,String l,String v)=>_metric(i,l,v,dark:active);
    final panel=_panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFE5F2EC), borderRadius: BorderRadius.circular(14)),
          child: Icon(ride.isFood?Icons.restaurant:ride.isParcel?Icons.inventory_2_outlined:active || completed ? Icons.check_circle_rounded : Icons.route_rounded, color: _green),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_stageTitle(ride.stage,parcel:ride.isParcel,food:ride.isFood),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: foreground)),
          Text('#$shortId', textDirection: TextDirection.ltr, style: TextStyle(color: secondary)),
        ])),
        Text('${ride.fareDzd} DZD', textDirection: TextDirection.ltr,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: accent)),
      ]),
      if(ride.isFood)Text(tr('توصيل الطعام — السعر المعروض رسوم التوصيل فقط، دون دفع فعلي.','Livraison repas — frais de livraison uniquement, aucun paiement réel.','Food delivery — delivery fee only; no real payment.')),
      if(ride.isParcel)...[
        const SizedBox(height:12),
        Text(tr('وزن الطرد','Poids du colis','Parcel weight')+': '+(ride.parcelWeightG==null?
          tr('غير مسجل (طلب قديم)','Non enregistré (ancien colis)','Not recorded (legacy parcel)'):formatParcelWeight(ride.parcelWeightG!))),
        if(active)...[
          Text(tr('المستلم الوهمي','Destinataire fictif','Demo recipient')+': '+(ride.recipientAlias??'—')),
          if(ride.recipientDemoPhone!=null)SelectableText(ride.recipientDemoPhone!,textDirection:TextDirection.ltr),
        ],
      ],
      const SizedBox(height: 18),
      Wrap(spacing: 20, runSpacing: 12, children: [
        metric(Icons.route_outlined, tr('المسافة', 'Distance', 'Distance'),
          '${(ride.distanceMeters / 1000).toStringAsFixed(1)} km'),
        metric(Icons.schedule_rounded, tr('المدة المقدرة', 'Durée estimée', 'Estimated time'), '$minutes min'),
        if (!terminal || completed)
          metric(Icons.payments_outlined, tr('الدفع التجريبي', 'Paiement test', 'Test payment'),
            tr('نقدًا', 'Espèces', 'Cash'))
        else
          metric(Icons.payments_outlined, tr('رسوم الإلغاء', 'Frais d’annulation', 'Cancellation fee'), '0 DZD'),
      ]),
      if(ride.pickupDistanceKm!=null && !active && !terminal)
        Padding(padding:const EdgeInsets.only(top:10),child:Text(
          tr('يبعد مكان الانطلاق نحو ${ride.pickupDistanceKm} كم (جويًا)',
            'Départ à ~${ride.pickupDistanceKm} km (à vol d’oiseau)',
            'Pickup ~${ride.pickupDistanceKm} km (straight-line)'),
          style:TextStyle(color:accent,fontWeight:FontWeight.w700))),
      if ((!terminal || completed) && ride.commissionDzd!=null && ride.driverNetDzd!=null) ...[
        const Divider(height:26),
        Text(tr('توزيع تقديري عند اكتمال الرحلة — لا دفع حقيقي',
          'Répartition estimée à la fin de la course — aucun paiement réel',
          'Estimated split on completion — no real payment'),
          style:TextStyle(color:secondary,fontSize:12)),
        const SizedBox(height:8),
        Wrap(spacing:18,runSpacing:10,children:[
          metric(Icons.account_balance_wallet_outlined,tr('حصة السائق','Part chauffeur','Driver share'),'${ride.driverNetDzd} DZD'),
          metric(Icons.percent_rounded,tr('عمولة Deligo','Commission Deligo','Deligo commission'),'${ride.commissionDzd} DZD'),
        ]),
      ],
      if (active && ride.pickup != null && ride.destination != null) ...[
        const Divider(height: 28),
        Text(ride.isFood?tr('المطعم','Restaurant','Restaurant'):ride.isParcel?tr('مكان الاستلام','Collecte','Parcel pickup'):tr('مكان الانطلاق', 'Départ', 'Pickup'), style: TextStyle(color: secondary)),
        SelectableText(ride.pickup!, textDirection: TextDirection.ltr),
        const SizedBox(height: 8),
        Text(ride.isDelivery?tr('مكان التسليم','Livraison','Delivery location'):tr('الوجهة', 'Destination', 'Destination'), style: TextStyle(color: secondary)),
        SelectableText(ride.destination!, textDirection: TextDirection.ltr),
      ],
      if (active) ...[
        if(ride.assignmentId!=null)TripChatButton(assignmentId:ride.assignmentId!,language:_language),
        DriverNavigationButtons(language:_language,pickup:ride.pickup,destination:ride.destination),
        SupportCenterButton(language:_language,rideId:ride.id),
        const Divider(height: 28),
      ],
      if (!completed) const SizedBox(height: 18),
      if (active && next != null) ...[
        FilledButton.icon(
          key: ValueKey('advance-${next.wireValue}'),
          onPressed: _busy ? null : () => _confirmAdvance(ride),
          icon: Icon(_advanceIcon(next)),
          label: Text(_advanceLabel(next,parcel:ride.isParcel,food:ride.isFood)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: ValueKey('close-assignment-${ride.assignmentId}'),
          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF9C382C)),
          onPressed: _busy || ride.assignmentId == null ? null : () => _confirmClose(ride),
          icon: const Icon(Icons.cancel_outlined),
          label: Text(ride.stage == DriverRideStage.inProgress
            ? (ride.isDelivery?tr('إنهاء التوصيل دون تسليم','Interrompre la livraison','End delivery without handoff'):tr('إنهاء مبكر للرحلة', 'Fin anticipée de course', 'End ride early'))
            : tr('إلغاء قبول الطلب', 'Annuler l’acceptation', 'Cancel acceptance')),
        ),
      ] else if (!terminal)
        FilledButton.icon(
          onPressed: _busy ? null : () => _confirmAccept(ride),
          icon: const Icon(Icons.check_rounded),
          label: Text(tr('قبول الطلب التجريبي', 'Accepter la demande test', 'Accept test request')),
        ),
      if (terminal && !completed) ...[
        const SizedBox(height: 8),
        if (ride.closeReason != null)
          Text('${closeActorLabel(ride.closedBy, _language)} · ${closeReasonLabel(ride.closeReason, _language)}'),
        Text(tr('السعر تقديري فقط — لا توجد دفعة حقيقية.', 'Prix estimatif uniquement — aucun paiement réel.', 'Estimate only — no real payment.'),
          style: TextStyle(color: secondary)),
      ],
      if (completed) ...[
        const SizedBox(height: 12),
        Text(ride.isDelivery?tr('تم التسليم في المحاكاة فقط، لا يوجد تسليم أو دفع حقيقي.','Livraison simulée uniquement.','Simulated delivery only. No actual handoff or payment.'):tr('انتهت الرحلة التجريبية. لا توجد دفعة حقيقية.',
          'Course de test terminée. Aucun paiement réel.',
          'Test ride finished. No real payment.'),
          style: TextStyle(color: secondary)),
      ],
    ]), color: active?const Color(0xFF153A39):completed?const Color(0xFFE8F6EF):Colors.white);
    return active?Theme(data:deligoTheme(driver:true,brightness:Brightness.dark),
      child:DefaultTextStyle(style:const TextStyle(color:Colors.white,fontSize:14),child:panel)):panel;
  }

  Widget _statusCard(DriverSnapshot s) {
    const surface=Color(0xFF18283C);
    return Padding(padding:const EdgeInsets.fromLTRB(12,10,12,10),child:Row(children:[
      Expanded(child:Material(color:surface,borderRadius:BorderRadius.circular(30),
        child:InkWell(borderRadius:BorderRadius.circular(30),
          onTap:_busy?null:()=>_mutate(()=>_api.setAvailable(!s.available)),
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:12),child:Row(children:[
            Icon(Icons.circle,size:13,color:s.available?deligoEmerald:const Color(0xFF98A2B3)),
            const SizedBox(width:8),
            Expanded(child:Text(s.available?tr('متصل','En ligne','Online'):tr('غير متصل','Hors ligne','Offline'),
              maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))),
            const Icon(Icons.expand_more,color:Colors.white,size:18),
          ]))))),
      const SizedBox(width:8),
      Expanded(child:Material(color:surface,borderRadius:BorderRadius.circular(30),child:InkWell(
        onTap:_openEarnings,borderRadius:BorderRadius.circular(30),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),child:Row(children:[
          const Icon(Icons.account_balance_wallet_outlined,color:deligoEmerald,size:24),const SizedBox(width:8),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(_estimatedEarnings==null?'—':'$_estimatedEarnings DA',maxLines:1,overflow:TextOverflow.ellipsis,
              textDirection:TextDirection.ltr,style:const TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.w700)),
            Text(tr('تقدير 24 س','Est. 24 h','Est. 24 h'),style:const TextStyle(color:Color(0xFFCAD5E3),fontSize:11)),
          ])),
        ]))))),
    ]));
  }

  Widget _launchOffer(TestRide ride){
    const surface=Color(0xFF153A39);
    const muted=Color(0xFFCAD5E3);
    final title=ride.isFood?tr('توصيل طعام','Livraison repas','Food delivery'):
      ride.isParcel?tr('توصيل طرد','Nouveau colis','Parcel delivery'):tr('رحلة جديدة','Nouvelle course','New ride');
    final distance='${(ride.distanceMeters/1000).toStringAsFixed(1)} km';
    final duration='${(ride.durationSeconds/60).ceil()} min';
    return Container(key:ValueKey('driver-card-${ride.assignmentId??ride.id}'),
      margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(18),
      decoration:BoxDecoration(color:surface,borderRadius:BorderRadius.circular(26),border:Border.all(color:const Color(0xFF28504D))),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Center(child:Container(width:44,height:5,decoration:BoxDecoration(color:const Color(0xFF98A2B3),borderRadius:BorderRadius.circular(8)))),
        const SizedBox(height:17),
        Row(children:[
          Image.asset('assets/deligo_launch/${ride.isFood?'food':ride.isParcel?'parcel':'ride'}.png',width:64,height:48,fit:BoxFit.contain,
            errorBuilder:(_,error,stack)=>Icon(ride.isFood?Icons.restaurant_outlined:ride.isParcel?Icons.inventory_2_outlined:Icons.directions_car_outlined,color:deligoEmerald,size:30)),
          const SizedBox(width:10),Expanded(child:Text(title,style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w700))),
          Text('${ride.fareDzd} DA',textDirection:TextDirection.ltr,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:31)),
        ]),
        const Divider(color:Color(0xFF43566A),height:24),
        Row(children:[
          const Icon(Icons.radio_button_checked,color:deligoEmerald,size:21),const SizedBox(width:12),
          Expanded(child:Text(tr('الانطلاق','Départ','Pickup'),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:17))),
          Text(ride.pickupDistanceKm==null?'—':'~${ride.pickupDistanceKm} km',style:const TextStyle(color:muted)),
        ]),
        const SizedBox(height:15),
        Row(children:[
          const Icon(Icons.crop_square_rounded,color:deligoEmerald,size:23),const SizedBox(width:10),
          Expanded(child:Text(tr('الوجهة','Destination','Destination'),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:17))),
          Text('$duration · $distance',style:const TextStyle(color:muted),textDirection:TextDirection.ltr),
        ]),
        if(ride.driverNetDzd!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(
          tr('حصتك التقديرية: ${ride.driverNetDzd} DA','Part estimée : ${ride.driverNetDzd} DA','Estimated share: ${ride.driverNetDzd} DA'),style:const TextStyle(color:muted))),
        if(ride.isParcel&&ride.parcelWeightG!=null)Padding(padding:const EdgeInsets.only(top:6),child:Text(
          formatParcelWeight(ride.parcelWeightG!),style:const TextStyle(color:muted))),
        const SizedBox(height:8),
        Text(tr('العناوين الدقيقة بعد القبول • طلب تجريبي','Adresses après acceptation • test','Addresses after acceptance • test'),
          style:const TextStyle(color:muted,fontSize:12)),
        const SizedBox(height:22),
        Row(children:[
          Expanded(child:OutlinedButton(onPressed:_busy?null:()=>setState(()=>_dismissedOffers.add(ride.id)),
            style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:const BorderSide(color:Color(0xFF8C9AAE)),
              minimumSize:const Size(0,56),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(19))),
            child:Text(tr('رفض','Refuser','Decline')))),
          const SizedBox(width:8),
          Expanded(flex:2,child:FilledButton.icon(onPressed:_busy?null:()=>_confirmAccept(ride),
            style:FilledButton.styleFrom(backgroundColor:deligoEmerald,foregroundColor:deligoMidnight,
              minimumSize:const Size(0,56),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(19))),
            icon:const Icon(Icons.arrow_forward_rounded),label:Text(tr('قبول','Accepter','Accept')))),
        ]),
        Text(tr('الرفض يخفي العرض من قائمتك فقط.','Refuser masque seulement cette offre.','Decline only hides this offer.'),
          style:const TextStyle(color:muted,fontSize:11)),
      ]),
    );
  }

  Widget _offerDashboard(DriverSnapshot s){
    final offers=s.offers.where((r)=>!_dismissedOffers.contains(r.id)).toList();
    return Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!s.available||offers.isEmpty) Container(padding:const EdgeInsets.all(20),
        decoration:BoxDecoration(color:const Color(0xFF153A39),borderRadius:BorderRadius.circular(24)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Icon(s.available?Icons.radar_rounded:Icons.pause_circle_outline,color:deligoEmerald,size:30),const SizedBox(height:10),
          Text(!s.available?tr('فعّل التوفر','Passez en ligne','Go online'):
            s.nearbyEnabled&&!s.locationReady?tr('في انتظار الموقع','En attente du GPS','Waiting for location'):
            tr('في انتظار الطلبات','En attente de courses','Waiting for requests'),
            style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.w800)),
          const SizedBox(height:8),
          Text(tr('تظهر هنا الطلبات الفعلية المتاحة لحسابك.','Les offres disponibles pour votre compte apparaissent ici.','Available offers for your account appear here.'),style:const TextStyle(color:Color(0xFFCAD5E3))),
        ])),
      for(final ride in offers)_launchOffer(ride),
      if(_dismissedOffers.isNotEmpty)TextButton(onPressed:()=>setState(()=>_dismissedOffers.clear()),
        style:TextButton.styleFrom(foregroundColor:deligoEmerald),child:Text(tr('عرض الطلبات المخفية','Afficher les offres masquées','Show hidden offers'))),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final s = _snapshot;
    return Directionality(
      textDirection: _language == 0 ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor:s?.approved==true?const Color(0xFF071F22):deligoPaper,
        drawer: Builder(builder:(drawerContext)=>DeligoPremiumDrawer(language:_language,driver:true,children:[
          DeligoMenuItem(icon:Icons.home_outlined,title:tr('الرئيسية','Accueil','Home'),onTap:(){Navigator.of(drawerContext).pop();setState(()=>_driverTab=0);}),
          DeligoMenuItem(icon:Icons.person_outline,title:tr('حسابي','Mon compte','My account'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeligoAccountPage(language:_language)));}),
          if(s?.approved==true)...[
            DeligoMenuItem(icon:Icons.directions_car_outlined,title:tr('مركبتي','Mon véhicule','My vehicle'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DriverVehiclePage(language:_language)));}),
            DeligoMenuItem(icon:Icons.work_outline,title:tr('طلبات الخدمات','Demandes de services','Service requests'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'driver',showRequests:true)));}),
            DeligoMenuItem(icon:Icons.grid_view_outlined,title:tr('الخدمات والأهلية','Services et agréments','Services & eligibility'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'driver')));}),
            DriverContactButton(key:const ValueKey('driver-contact'),language:_language),
            DriverDetailsButton(key:const ValueKey('driver-details'),language:_language),
            TestLedgerButton(language:_language),
            SupportCenterButton(language:_language),
          ],
          const Divider(),DeligoPhoneNotificationsTile(language:_language),
          DeligoUpdateButton(language:_language,role:'driver'),
          DeligoLanguageTile(language:_language,onChanged:(v)=>setState(()=>_language=v)),
          DeligoMenuItem(icon:Icons.logout_rounded,title:tr('خروج','Déconnexion','Sign out'),onTap:_busy?null:(){Navigator.of(drawerContext).pop();_signOut();}),
        ])),
        appBar: AppBar(
          backgroundColor:s?.approved==true?const Color(0xFF071F22):Colors.white,
          foregroundColor:s?.approved==true?Colors.white:deligoInk,
          title: DeligoBrandTitle(driver:true,onDark:s?.approved==true),
          actions: [
            NotificationBell(role:'driver',language:_language),
            // DELIGO40: account and language in drawer.
            PushTestButton(language:_language,role:'driver',showControl:false),
            const SizedBox(width: 8),
          ],
        ),
        bottomNavigationBar:s?.approved==true?Theme(data:deligoTheme(driver:true,brightness:Brightness.dark),child:ClipRRect(
          borderRadius:const BorderRadius.vertical(top:Radius.circular(24)),child:NavigationBar(
          backgroundColor:const Color(0xFF102F31),indicatorColor:const Color(0xFF21574D),height:68,
          selectedIndex:_driverTab,onDestinationSelected:(v){if(v==3){_accountPage();}else{setState(()=>_driverTab=v);}},
          destinations:[
            NavigationDestination(icon:const Icon(Icons.home_outlined),label:tr('الرئيسية','Accueil','Home')),
            NavigationDestination(icon:const Icon(Icons.directions_car_outlined),label:tr('الطلبات','Courses','Orders')),
            NavigationDestination(icon:const Icon(Icons.bar_chart_rounded),label:tr('الأرباح','Revenus','Earnings')),
            NavigationDestination(icon:const Icon(Icons.person_outline),label:tr('حسابي','Compte','Account')),
          ]))):null,
        body: IndexedStack(index:s?.approved==true?_driverTab:1,children:[
          if(s!=null&&s.approved)SafeArea(child:DriverMarketHome(
            key:ValueKey('driver-services-${Supabase.instance.client.auth.currentUser?.id}'),
            language:_language,available:s.available,busy:_busy,
            onAvailability:(){_mutate(()=>_api.setAvailable(!s.available));if(!s.available)setState(()=>_driverTab=1);},
            onVehicle:_vehiclePage,onServices:()=>_servicesPage(),onErrands:()=>_servicesPage('errands'),
            onRequests:()=>setState(()=>_driverTab=1),
            mapPreview:_driverTab==0&&const String.fromEnvironment('GEOAPIFY_API_KEY').isNotEmpty
              ?FlowMapPreview(language:_language,dark:true,onOpen:()=>setState(()=>_driverTab=1),
                apiKey:const String.fromEnvironment('GEOAPIFY_API_KEY')):null,
          ))else const SizedBox.shrink(),
          SafeArea(
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            trackVisibility: true,
            interactive: true,
            thickness: 10,
            radius: const Radius.circular(12),
            scrollbarOrientation: ScrollbarOrientation.right,
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: s?.approved==true?const EdgeInsets.only(bottom:24):const EdgeInsets.fromLTRB(20, 14, 20, 32),
                children: [
                  Center(child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (_busy) const SizedBox(height: 10),
                      if (_message != null) Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _panel(Text(_messageText(_message!))),
                      ),
                      if (_failed)
                        _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _sectionTitle(tr('تعذر تحميل البيانات', 'Chargement impossible', 'Unable to load data')),
                          const SizedBox(height: 8),
                          Text(tr('تحقق من الاتصال ومن تنفيذ ملف SQL الخاص بالسائق. ثم أعد التحديث.',
                            'Vérifiez votre connexion et la migration SQL chauffeur, puis réessayez.',
                            'Check your connection and the driver SQL migration, then retry.')),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _busy ? null : () => _refresh(), child: Text(tr('إعادة المحاولة', 'Réessayer', 'Retry'))),
                        ]))
                      else if (s == null)
                        _panel(Text(tr('جاري التحقق من حساب السائق…', 'Vérification du compte chauffeur…', 'Checking driver account…')))
                      else if (!s.approved)
                        _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          const Icon(Icons.lock_outline_rounded, size: 40, color: _green),
                          const SizedBox(height: 12),
                          _sectionTitle(tr('حساب غير معتمد', 'Compte non approuvé', 'Account not approved')),
                          const SizedBox(height: 8),
                          DriverApplicationPanel(language:_language,onCheckDriver:()=>_refresh()),
                        ]))
                      else ...[
                        _statusCard(s),
                        if(s.active!=null)...[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:_panel(
                            DriverTrackingPanel(
          key: ValueKey('simulation-${s.active!.assignmentId ?? s.active!.id}'),
          ride: s.active!,
          apiKey: const String.fromEnvironment('GEOAPIFY_API_KEY'),
          language: _language,
        ))),
                          Padding(padding:const EdgeInsets.all(12),child:_rideCard(s.active!,active:true)),
                        ],
                        KeyedSubtree(
                          key:ValueKey('location-panel-${Supabase.instance.client.auth.currentUser?.id}'),
                          child:DispatchLocation(
                          key:ValueKey('dispatch-${Supabase.instance.client.auth.currentUser?.id}'),
                          owner:Supabase.instance.client.auth.currentUser?.id??'',
                          language:_language,initialKm:s.initialKm,maxKm:s.maxKm,
                          expandSeconds:s.expandSeconds,locationReady:s.locationReady,
                          nearbyEnabled:s.nearbyEnabled,canMatch:s.nearbyEnabled&&s.available&&s.active==null&&!_loggingOut,
                          onChanged:()=>_refresh(quiet:true),
                          afterMap:s.active==null?_offerDashboard(s):null,
                          immersive:true)),
                        Padding(padding:const EdgeInsets.all(12),child:Column(children:[
                          ReleaseAnnouncement(language:_language),
                          SpecialInbox(language:_language),
                        ])),
                        const SizedBox(height:12),
                        // DELIGO39: account and earnings moved to drawer.
                        const SizedBox(height:22),
                        if(s.active==null)...[
                          if(s.history.isNotEmpty)...[
                            const SizedBox(height:16),
                            Card(margin:EdgeInsets.zero,child:ExpansionTile(
                              key:const PageStorageKey('driver-history-group'),
                              leading:const Icon(Icons.history,color:_green),
                              title:Text(tr('سجل الطلبات','Historique','Request history')),
                              subtitle:Text('${s.history.length}'),
                              children:[for(final ride in s.history)_compactRequest(ride)],
                            )),
                          ],
                        ],
                      ],
                    ]),
                  )),
                ],
              ),
            ),
          ),
        ),
        if(s?.approved==true)SafeArea(child:Theme(data:deligoTheme(driver:true,brightness:Brightness.dark),child:Material(color:deligoMidnight,child:ListView(
          padding:const EdgeInsets.all(16),children:[
            Text(tr('أرباحي','Mes revenus','My earnings'),style:const TextStyle(color:Colors.white,fontSize:27,fontWeight:FontWeight.w800)),
            const SizedBox(height:12),
            TestLedgerPanel(key:ValueKey('driver-ledger-${Supabase.instance.client.auth.currentUser?.id}'),language:_language,admin:false,marketDark:true),
          ],
        ))))else const SizedBox.shrink(),
        ]),
      ),
    );
  }
}
