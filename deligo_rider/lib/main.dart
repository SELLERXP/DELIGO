import 'flow_map_preview.dart';
import 'app_updates.dart';
import 'package:flutter/foundation.dart';
import 'parcel_weight.dart';
import 'food_catalog.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'release_common.dart';
import 'release_account.dart';
import 'special_services.dart';

import 'auth_gate.dart';

import 'ride_map.dart';
import 'routing_service.dart';
import 'ride_request_service.dart';
import 'ride_history.dart';
import 'deligo_design.dart';
import 'deligo_premium.dart';
import 'rider_enrollment.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'address_service.dart';
import 'market_home.dart';
import 'ride_history_service.dart';
import 'support_center.dart';
import 'test_tariff.dart';

import 'notification_bell.dart';
import 'push_test.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (url.isEmpty && key.isEmpty) {
    // Offline map/route preview remains available for development.
    runApp(const DeligoApp());
    return;
  }
  // Never initialize the client with a privileged key.
  final projectUrl = Uri.tryParse(url.trim());
  if (projectUrl == null || projectUrl.scheme != 'https' || projectUrl.host.isEmpty
      || !key.trim().startsWith('sb_publishable_')) {
    runApp(const _SetupError());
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
    runApp(const DeligoApp(authEnabled: true));
  } catch (_) {
    runApp(const _SetupError());
  }
}

class _SetupError extends StatelessWidget {
  const _SetupError();
  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('تعذر إعداد Supabase. تحقق من عنوان المشروع ومفتاح Publishable Key وأعد التشغيل.'),
          ),
        ),
      ),
    ),
  );
}

const _green = deligoGreen;
const _ink = deligoInk;
const _paper = deligoPaper;

class DeligoApp extends StatelessWidget {
  const DeligoApp({
    super.key,
    this.geoapifyKey = const String.fromEnvironment('GEOAPIFY_API_KEY'),
    this.authEnabled = false,
  });

  final String geoapifyKey;
  final bool authEnabled;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Deligo',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
      theme: deligoTheme(driver:false),
      home: authEnabled
          ? DeligoAuthGate(
              signedInBuilder: (context, language) => RiderEnrollmentGate(
                key: ValueKey(Supabase.instance.client.auth.currentUser?.id), language: language,
                child: DeligoHome(apiKey:geoapifyKey,authenticated:true,initialLanguage:language),
              ),
            )
          : DeligoHome(apiKey: geoapifyKey),
    );
  }
}

class DeligoHome extends StatefulWidget {
  const DeligoHome({
    super.key,
    required this.apiKey,
    this.authenticated = false,
    this.initialLanguage = 0,
  });

  final String apiKey;
  final bool authenticated;
  final int initialLanguage;

  @override
  State<DeligoHome> createState() => _DeligoHomeState();
}

class _DeligoHomeState extends State<DeligoHome> {
  final _form = GlobalKey<FormState>();
  int _homeTab=0;
  bool _bookingVisible=false,_intercity=false;
  final _homePlaces=<String,PlaceResult>{};

  @override void initState(){
    super.initState();
    if(widget.authenticated)unawaited(_loadHomePlaces());
  }
  Future<void> _loadHomePlaces()async{
    final owner=Supabase.instance.client.auth.currentUser?.id;
    if(owner==null)return;
    try{
      final prefs=await SharedPreferences.getInstance();
      final raw=jsonDecode(prefs.getString('deligo_local_places_v1_$owner')??'{}');
      if(!mounted||Supabase.instance.client.auth.currentUser?.id!=owner)return;
      if(raw is! Map)return;
      final parsed=<String,PlaceResult>{};
      for(final slot in ['home','work']){
        final place=PlaceResult.parse(raw[slot],requireCountry:false);
        if(place!=null)parsed[slot]=place;
      }
      setState((){_homePlaces.clear();_homePlaces.addAll(parsed);});
    }catch(_){if(mounted)setState(_homePlaces.clear);}
  }
  bool get _bookingLocked=>_parcelLocked||_calculatingRoute||_signingOut;
  void _showHome(){
    setState((){_homeTab=0;_bookingVisible=false;});
    if(widget.authenticated)unawaited(_loadHomePlaces());
  }
  void _openBooking(bool parcel,{bool intercity=false}){
    if(_bookingLocked){
      setState((){_homeTab=0;_bookingVisible=true;});
      return;
    }
    _chooseService(parcel);
    setState((){_homeTab=0;_bookingVisible=true;_intercity=intercity;});
  }
  Future<void> _openFavorite(String slot)async{
    if(_bookingLocked)return;
    await _loadHomePlaces();
    if(!mounted||_bookingLocked)return;
    _openBooking(false);
    final place=_homePlaces[slot];
    if(place!=null){
      _setMapPoint(RidePoint.destination,place.point);
      _setMapAddress(RidePoint.destination,place.point,place.label);
    }else{
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr(
        'اختر المكان واحفظه من قسم المنزل والعمل في الخريطة.','Choisissez un lieu puis enregistrez-le dans Domicile et travail.','Choose a place and save it under Home and work on the map.'))));
    }
  }
  void _openSpecial(String code)=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'rider',initialCode:code)));
  void _openFood()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>FoodCatalogPage(language:_language)));

  String? _pricingError;
  final _pageScrollController = ScrollController();
  final _pickup = TextEditingController();
  final _destination = TextEditingController();
  late int _language = widget.initialLanguage;
  bool _parcel=false;
  final _weightController=TextEditingController();
  int? get _parcelWeightG=>parseParcelWeight(_weightController.text);
  final _recipient=TextEditingController(text:'Recipient 1');
  final _demoPhone=TextEditingController(text:'0000000001');
  bool get _recipientValid=>_recipient.text.trim().runes.length>=2&&
    _recipient.text.trim().runes.length<=40&&RegExp(r'^000[0-9]{7}$').hasMatch(_demoPhone.text.trim());
  bool get _parcelValid=>!_parcel||(_recipientValid&&_parcelWeightG!=null&&(_pricing==null||_pricing!.allowsWeight(_parcelWeightG!)));
  bool get _parcelLocked=>_savingRide||_rideSaveFailed||_savedRide!=null;
  String tr(String ar,String fr,String en)=>[ar,fr,en][_language];
  String _tariffFailure(Object error){
    if(error is TimeoutException)return 'timeout';
    if(error is FormatException){
      if(error.message=='Pricing unavailable')return 'approval';
      return 'format';
    }
    if(error is PostgrestException && (error.code=='42501'||error.code=='PGRST301'))return 'approval';
    return 'connection';
  }
  String _pricingMessage(RideRoute route){
    if(!route.distanceMeters.isFinite||route.distanceMeters<1||route.distanceMeters>500000)
      return tr('المسافة خارج النطاق التجريبي (حتى 500 كم).','Distance hors limite de test (500 km).','Distance outside the 500 km test limit.');
    if(_parcel&&(_parcelWeightG==null||(_pricing!=null&&!_pricing!.allowsWeight(_parcelWeightG!))))
      return tr('أدخل وزن الطرد ضمن الحدود المحددة.','Saisissez un poids autorisé.','Enter a parcel weight within the allowed limits.');
    return switch(_pricingError){
      'approval'=>tr('حساب الزبون غير مخول بقراءة التعريفة.','Compte non autorisé à lire le tarif.','Rider account cannot read the tariff.'),
      'timeout'=>tr('انتهت مهلة قراءة التعريفة. أعد الحساب.','Délai de lecture dépassé. Recalculez.','Tariff request timed out. Recalculate.'),
      'format'=>tr('بيانات التعريفة غير صالحة أو ناقصة. راجع المدير.','Tarif incomplet ou invalide. Contactez le gestionnaire.','Tariff data is invalid or incomplete. Contact admin.'),
      _=>tr('تعذر الاتصال بخدمة التعريفة. أعد الحساب.','Connexion au tarif indisponible. Recalculez.','Tariff connection unavailable. Recalculate.'),
    };
  }
  int? _estimate(TestTariff? tariff,RideRoute route){
    if(_parcel&&_parcelWeightG==null)return null;
    return tariff?.estimate(route.distanceMeters,parcelWeightG:_parcel?_parcelWeightG:null);
  }
  void _chooseService(bool parcel){
    if(_savingRide||_rideSaveFailed||_parcel==parcel)return;
    setState((){_parcel=parcel;_invalidateRoute();});
  }
  Widget _parcelInputs()=>Container(
    padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18),
      border:Border.all(color:const Color(0xFFE0E8E3))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(tr('تفاصيل الطرد','Détails du colis','Parcel details'),
        style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:_ink)),
      const SizedBox(height:8),
      Text(tr('اختبار فقط: اسم مستعار ورقم وهمي يبدأ بـ 000. لا تدخل بيانات حقيقية.',
        'Test : pseudonyme et numéro fictif commençant par 000. Aucune donnée réelle.',
        'Test only: use an alias and a fake number starting with 000. No real personal data.')),
      const SizedBox(height:12),
      Text(tr('اختيار وزن سريع (كغ)','Poids rapide (kg)','Quick weight (kg)'),style:const TextStyle(fontWeight:FontWeight.w700)),
      const SizedBox(height:6),
      Row(children:[
        for(final kg in [5,15,30]) ...[
          if(kg!=5)const SizedBox(width:6),
          Expanded(child:ChoiceChip(
            label:Column(mainAxisSize:MainAxisSize.min,children:[
              const Icon(Icons.inventory_2_outlined,size:24),
              const SizedBox(height:5),Text('$kg kg',textDirection:TextDirection.ltr),
            ]),
            labelPadding:const EdgeInsets.symmetric(vertical:10),
            showCheckmark:false,selected:_parcelWeightG==kg*1000,
            onSelected:_parcelLocked||(_pricing!=null&&!_pricing!.allowsWeight(kg*1000))?null:(selected){
              if(!selected)return;
              setState((){
                _weightController.text='$kg';
                if(_pricing!=null&&_route!=null)_pricingFailed=_estimate(_pricing,_route!)==null;
              });
            },
          )),
        ],
      ]),
      const SizedBox(height:8),
      TextField(controller:_weightController,enabled:!_parcelLocked,
        keyboardType:const TextInputType.numberWithOptions(decimal:true),
        textDirection:TextDirection.ltr,maxLength:8,
        onChanged:(_)=>setState((){
          if(_pricing!=null&&_route!=null)_pricingFailed=_estimate(_pricing,_route!)==null;
        }),
        decoration:InputDecoration(
          labelText:tr('وزن الطرد بالكيلوغرام','Poids du colis en kg','Parcel weight in kg'),
          hintText:'2.5',suffixText:'kg',
          helperText:_pricing==null?tr('الحدود يحددها المدير. احسب المسار للتحقق.','Limites définies par le gestionnaire. Calculez le trajet.','Admin sets limits. Calculate route to verify.'):
            '${formatParcelWeight(_pricing!.minWeightG)} – ${formatParcelWeight(_pricing!.maxWeightG)}',
          errorText:_weightController.text.isNotEmpty&&(_parcelWeightG==null||(_pricing!=null&&!_pricing!.allowsWeight(_parcelWeightG!)))?
            tr('أدخل وزنًا صالحًا','Poids invalide','Invalid weight'):null,
          border:const OutlineInputBorder())),
      const SizedBox(height:12),
      TextField(controller:_recipient,enabled:!_parcelLocked,maxLength:40,
        onChanged:(_)=>setState((){}),decoration:InputDecoration(
          labelText:tr('اسم المستلم الوهمي','Pseudonyme du destinataire','Recipient test alias'),
          border:const OutlineInputBorder())),
      const SizedBox(height:8),
      TextField(controller:_demoPhone,enabled:!_parcelLocked,maxLength:10,keyboardType:TextInputType.number,
        textDirection:TextDirection.ltr,onChanged:(_)=>setState((){}),
        decoration:InputDecoration(labelText:tr('رقم وهمي (000...)','Numéro fictif (000...)','Demo number (000...)'),
          border:const OutlineInputBorder())),
      if(!_recipientValid)Text(tr('أدخل اسمًا من 2 إلى 40 حرفًا ورقمًا وهميًا من 10 أرقام يبدأ بـ 000.',
        'Saisissez 2–40 caractères et 10 chiffres commençant par 000.',
        'Use 2–40 characters and a 10-digit number starting with 000.'),style:const TextStyle(color:Colors.red)),
    ]),
  );
  bool _signingOut = false;
  LatLng? _pickupPoint;
  LatLng? _destinationPoint;
  RideRoute? _route;
  TestTariff? _pricing;
  bool _pricingFailed=false;
  RouteIssue? _routeIssue;
  bool _calculatingRoute = false;
  int _routeRequest = 0;
  bool _savingRide = false;
  bool _rideSaveFailed = false;
  String? _clientRequestId;
  SavedTestRide? _savedRide;

  // Arabic, French, English. The form can also be previewed offline.
  static const _copy = <String, List<String>>{
    'welcome': ['مرحبًا بك في Deligo', 'Bienvenue sur Deligo', 'Welcome to Deligo'],
    'headline': ['وين رايح اليوم؟', 'On va où aujourd’hui ?', 'Where to today?'],
    'intro': ['رحلتك تبدأ من هنا.', 'Votre trajet commence ici.', 'Your journey starts here.'],
    'services': ['خدماتنا', 'Nos services', 'Our services'],
    'ride': ['تنقل', 'Transport', 'Ride'],
    'rideDesc': ['احجز رحلتك', 'Réserver un trajet', 'Book a ride'],
    'parcel': ['توصيل الطرود', 'Livraison de colis', 'Parcel delivery'],
    'soon': ['قريبًا', 'Bientôt', 'Coming soon'],
    'plan': ['خطط لرحلتك', 'Préparez votre trajet', 'Plan your ride'],
    'pickup': ['مكان الانطلاق', 'Lieu de départ', 'Pickup location'],
    'destination': ['الوجهة', 'Destination', 'Destination'],
    'required': ['يرجى إدخال المكان', 'Veuillez saisir un lieu', 'Please enter a location'],
    'different': ['اختر وجهة مختلفة', 'Choisissez une autre destination', 'Choose a different destination'],
    'preview': ['معاينة الرحلة', 'Prévisualiser le trajet', 'Preview ride'],
    'close': ['إغلاق', 'Fermer', 'Close'],
    'demo': [
      'نسخة تجريبية: لن يتم إرسال طلب حقيقي.',
      'Version de démonstration : aucune course réelle ne sera réservée.',
      'Demo version: no real ride will be requested.',
    ],
    'payment': ['الدفع نقدًا (DZD)', 'Paiement en espèces (DZD)', 'Cash payment (DZD)'],
    'language': ['اللغة', 'Langue', 'Language'],
    'logout': ['تسجيل الخروج', 'Se déconnecter', 'Sign out'],
    'logoutError': ['تعذر تسجيل الخروج. حاول مجددًا.', 'Déconnexion impossible. Réessayez.', 'Could not sign out. Try again.'],
    'profileConnected': ['الحساب متصل بقاعدة البيانات', 'Compte connecté à la base de données', 'Account connected to database'],
    'profileLoading': ['جارٍ التحقق من الحساب...', 'Vérification du compte...', 'Checking account...'],
    'profileFailed': ['تعذر قراءة ملف الحساب. تحقق من SQL.', 'Profil indisponible. Vérifiez la migration SQL.', 'Profile unavailable. Check the SQL migration.'],
    'retry': ['إعادة المحاولة', 'Réessayer', 'Retry'],
    'mapTitle': ['خريطة الرحلة', 'Carte du trajet', 'Ride map'],
    'mapInstructions': [
      'اختر نقطة الانطلاق أو الوجهة، ثم اضغط على الخريطة. تبدأ الخريطة من الجزائر العاصمة.',
      'Choisissez un point, puis touchez la carte. La carte commence à Alger.',
      'Choose pickup or destination, then tap the map. The map starts in Algiers.',
    ],
    'mapNoKey': [
      'الخريطة غير مفعلة. أعد التشغيل باستخدام مفتاح Geoapify الخاص بالتجربة.',
      'Carte non activée. Relancez avec votre clé Geoapify de test.',
      'Map not enabled. Restart with your Geoapify development key.',
    ],
    'mapClear': ['مسح النقطتين', 'Effacer les deux points', 'Clear both points'],
    'calculate': ['حساب المسار والسعر', 'Calculer le trajet et le prix', 'Calculate route and fare'],
    'calculating': ['جاري حساب المسار...', 'Calcul du trajet...', 'Calculating route...'],
    'selectBoth': ['حدد النقطتين على الخريطة أولًا.', 'Choisissez les deux points sur la carte.', 'Select both points on the map first.'],
    'routeSummary': ['تفاصيل الرحلة', 'Détails du trajet', 'Ride details'],
    'distance': ['المسافة', 'Distance', 'Distance'],
    'duration': ['المدة المقدرة', 'Durée estimée', 'Estimated time'],
    'fare': ['السعر التجريبي المقدر', 'Prix test estimé', 'Estimated test fare'],
    'priceUnavailable': ['تعذر قراءة التعريفة الجديدة أو المسافة خارج نطاق الاختبار. أعد الحساب.', 'Tarif indisponible ou distance hors test. Recalculez.', 'Tariff unavailable or distance outside test limits. Recalculate.'],
    'saveTestRide': ['إرسال طلب رحلة تجريبي', 'Envoyer une demande de test', 'Submit a test ride'],
    'savingTestRide': ['جارٍ حفظ الطلب...', 'Enregistrement...', 'Saving test ride...'],
    'saveTestNote': [
      'سيعيد الخادم حساب المسار والسعر ويحفظ طلبًا للاختبار فقط. لن يتم إرسال سائق أو خصم أي مبلغ.',
      'Le serveur recalculera le trajet et le prix. Aucun chauffeur ni paiement réel.',
      'The server recalculates the route and fare. No real driver or payment.',
    ],
    'confirmTestRide': ['تأكيد حفظ الطلب', 'Confirmer la demande', 'Confirm test request'],
    'cancel': ['إلغاء', 'Annuler', 'Cancel'],
    'followRide': [
      'تابع حالة القبول في قسم رحلاتي أعلى الصفحة.',
      'Suivez le statut dans Mes courses en haut de la page.',
      'Follow acceptance status in My rides at the top of the page.',
    ],
    'savedTestRide': ['تم حفظ طلب الرحلة التجريبي', 'Demande de test enregistrée', 'Test ride saved'],
    'rideId': ['رقم الطلب', 'Référence', 'Request ID'],
    'serverFare': ['السعر المحسوب على الخادم (تجريبي)', 'Prix serveur (test)', 'Server-calculated fare (test)'],
    'saveRideFailed': [
      'لم يتم تأكيد حفظ الطلب. تحقق من الاتصال وإعداد وظيفة الحجز، ثم أعد المحاولة بنفس النقطتين.',
      'Enregistrement non confirmé. Vérifiez la connexion et la fonction de réservation, puis réessayez avec les mêmes points.',
      'Save not confirmed. Check your connection and the booking function, then retry with the same points.',
    ],
    'km': ['كم', 'km', 'km'],
    'min': ['دقيقة', 'min', 'min'],
    'fareNote': [
      'تقدير تجريبي. يحسب الخادم السعر النهائي للاختبار حسب المسافة والتعريفة عند حفظ الطلب؛ قد يختلف عن المعاينة. لا دفع حقيقي.',
      'Estimation test. Le serveur calcule le prix lors de l’enregistrement selon le trajet et le tarif en vigueur ; il peut différer. Aucun paiement réel.',
      'Test estimate. The server calculates the stored price using route and tariff at booking; it may differ. No real payment.', 
    ],
    'noRoute': ['لم يتم العثور على مسار. اختر نقطتين مختلفتين وقريبتين من الطريق.', 'Aucun itinéraire. Choisissez deux points distincts proches d’une route.', 'No route found. Choose two distinct points near a road.'],
    'invalidKey': ['تحقق من مفتاح Geoapify وإعدادات استخدامه.', 'Vérifiez la clé Geoapify et ses restrictions.', 'Check your Geoapify key and restrictions.'],
    'quota': ['تم بلوغ حد الاستخدام. حاول لاحقًا.', 'Quota atteint. Réessayez plus tard.', 'Usage limit reached. Try again later.'],
    'connection': ['تعذر الاتصال بخدمة المسارات. حاول مجددًا.', 'Impossible de joindre le service. Réessayez.', 'Could not reach the routing service. Try again.'],
    'invalidResponse': ['تعذر قراءة المسار. حاول مجددًا.', 'Réponse de trajet invalide. Réessayez.', 'Could not read the route. Try again.'],
    'mapError': [
      'تعذر تحميل بعض أجزاء الخريطة. تحقق من الاتصال ومفتاح Geoapify وحدود الاستخدام.',
      'Certaines tuiles ne se chargent pas. Vérifiez la connexion, la clé et le quota Geoapify.',
      'Some map tiles failed to load. Check your connection, Geoapify key and quota.',
    ],
  };

  String t(String key) {
    if(_parcel){
      final value=switch(key){
        'pickup'=>tr('مكان استلام الطرد','Lieu de collecte','Parcel pickup'),
        'destination'=>tr('مكان التسليم','Lieu de livraison','Delivery location'),
        'plan'=>tr('خطط للتوصيل','Planifier la livraison','Plan delivery'),
        'mapTitle'=>tr('خريطة التوصيل','Carte de livraison','Delivery map'),
        'routeSummary'=>tr('تفاصيل التوصيل','Détails de livraison','Delivery details'),
        'preview'=>tr('معاينة التوصيل','Aperçu de livraison','Preview delivery'),
        'saveTestRide'=>tr('إرسال طلب توصيل تجريبي','Envoyer une livraison test','Submit test delivery'),
        'savedTestRide'=>tr('تم حفظ طلب التوصيل التجريبي','Livraison test enregistrée','Test delivery saved'),
        'followRide'=>tr('تابع حالة الطرد في قسم طلباتي.','Suivez le colis dans Mes demandes.','Track the parcel in My requests.'),
        _=>null,
      };
      if(value!=null)return value;
    }
    return _copy[key]![_language];
  }

  TextDirection get _direction =>
      _language == 0 ? TextDirection.rtl : TextDirection.ltr;

  @override
  void dispose() {
    _pageScrollController.dispose();
    _weightController.dispose();
    _recipient.dispose();
    _demoPhone.dispose();
    _pickup.dispose();
    _destination.dispose();
    super.dispose();
  }

  String _formatPoint(LatLng point) =>
      '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}';

  Future<void> _signOut() async {
    if (_signingOut || _savingRide || !widget.authenticated) return;
    setState(() => _signingOut = true);
    try {
      await DeligoPush.beforeSignOut('rider');
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('logoutError'))));
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  void _invalidateRoute() {
    _savedRide = null;
    _clientRequestId = null;
    _rideSaveFailed = false;
    _savingRide = false;
    _routeRequest++;
    _route = null;
    _pricing = null;
    _pricingFailed=false;
    _routeIssue = null;
    _calculatingRoute = false;
  }

  Future<void> _calculateRoute() async {
    final pickup = _pickupPoint;
    final destination = _destinationPoint;
    if (pickup == null || destination == null || _calculatingRoute || _savingRide || _savedRide != null) return;

    final request = ++_routeRequest;
    setState(() {
      _route = null;
      _pricing=null;
      _pricingFailed=false;
      _routeIssue = null;
      _calculatingRoute = true;
    });
    try {
      final route = await GeoapifyRoutingService(apiKey: widget.apiKey)
          .calculate(pickup, destination);
      TestTariff? tariff;
      String? pricingError;
      try {
        tariff=widget.authenticated?await TestTariff.load(parcel:_parcel):(_parcel?TestTariff.parcelOffline:TestTariff.offline);
      }catch(error){pricingError=_tariffFailure(error);tariff=null;}
      if (mounted && request == _routeRequest) {
        setState(() {
          _route=route;
          _pricing=tariff;
          _pricingError=pricingError;
          _pricingFailed=tariff==null||_estimate(tariff,route)==null;
        });
      }
    } on RouteFailure catch (failure) {
      if (mounted && request == _routeRequest) {
        setState(() => _routeIssue = failure.issue);
      }
    } finally {
      if (mounted && request == _routeRequest) {
        setState(() => _calculatingRoute = false);
      }
    }
  }

  Future<void> _saveTestRide() async {
    final pickup = _pickupPoint;
    final destination = _destinationPoint;
    if (!widget.authenticated || _savingRide || _savedRide != null ||
        _route == null || pickup == null || destination == null || !_parcelValid) return;

    if (_estimate(_pricing,_route!)==null) return;
    // Refresh the tariff immediately before a first confirmation. On ambiguous
    // retries, preserve the earlier estimate and idempotency key; the saved
    // server row (if it exists) remains authoritative.
    if (_clientRequestId==null) {
      final version=_routeRequest;
      setState(()=>_savingRide=true);
      try {
        final tariff=await TestTariff.load(parcel:_parcel);
        if(!mounted||version!=_routeRequest)return;
        setState((){_pricing=tariff;_pricingError=null;_pricingFailed=_estimate(tariff,_route!)==null;});
      } catch (error) {
        if(mounted&&version==_routeRequest)setState((){_pricing=null;_pricingError=_tariffFailure(error);_pricingFailed=true;});
        return;
      } finally {
        if(mounted&&version==_routeRequest)setState(()=>_savingRide=false);
      }
    }
    if(!mounted||_pricing==null||_route==null||_estimate(_pricing,_route!)==null)return;
    // Do not send anything until the user explicitly confirms this test request.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: _direction,
        child: AlertDialog(
          title: Text(t('confirmTestRide')),
          content: Text('${_parcel?tr('طرد','Colis','Parcel')+' · '+formatParcelWeight(_parcelWeightG!)+'\n':''}${t('fare')}: ${_fareText(_route!)}\n\n${t('saveTestNote')}\n${t('fareNote')}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(t('confirmTestRide')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || _savingRide || _savedRide != null) return;
    if (_pickupPoint != pickup || _destinationPoint != destination || _route == null) return;

    // Reuse the same ID when retrying an ambiguous network result.
    final requestId = _clientRequestId ??= newRideRequestId();
    final requestVersion = _routeRequest;
    setState(() {
      _savingRide = true;
      _rideSaveFailed = false;
    });
    try {
      final saved = await const RideRequestService().create(
        clientRequestId: requestId,
        pickup: pickup,
        destination: destination,
        parcelWeightG: _parcel?_parcelWeightG:null,
        recipientAlias: _parcel?_recipient.text.trim():null,
        recipientDemoPhone: _parcel?_demoPhone.text.trim():null,
      );
      if (mounted && requestVersion == _routeRequest) {
        setState(() { _savedRide = saved; _homeTab=1; });
      }
    } catch (_) {
      // Never print raw error details which might contain credentials.
      if (mounted && requestVersion == _routeRequest) {
        setState(() => _rideSaveFailed = true);
      }
    } finally {
      if (mounted && requestVersion == _routeRequest) {
        setState(() => _savingRide = false);
      }
    }
  }

  Widget _savedRideCard(SavedTestRide ride) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFE0F3EB),
      border: Border.all(color: _green),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.check_circle_outline, color: _green),
            const SizedBox(width: 8),
            Expanded(child: Text(t('savedTestRide'),
                style: const TextStyle(fontWeight: FontWeight.w800, color: _green))),
          ],
        ),
        const SizedBox(height: 12),
        Text(t('rideId')),
        SelectableText(ride.id, textDirection: TextDirection.ltr),
        const SizedBox(height: 10),
        Text('${t('distance')}: ${(ride.distanceMeters / 1000).toStringAsFixed(1)} ${t('km')}'),
        Text('${t('duration')}: ${(ride.durationSeconds / 60).ceil()} ${t('min')}'),
        Text('${t('serverFare')}: ${ride.fareDzd} DZD', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(t('saveTestNote'), style: const TextStyle(fontSize: 12, color: Color(0xFF52645E))),
        const SizedBox(height: 6),
        Text(t('followRide'), style: const TextStyle(fontSize: 13, color: _green, fontWeight: FontWeight.w700)),
      ],
    ),
  );

  Widget _metric(String label, String value) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF52645E), fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(
            color: _green, fontWeight: FontWeight.w800, fontSize: 20,
          )),
        ],
      ),
    );
  }

  String _fareText(RideRoute route) {
    final fare=_estimate(_pricing,route);
    return fare==null?'—':'$fare DZD';
  }

  String _tariffText(TestTariff price) => [
    'الانطلاق ${price.baseDzd} DZD · لكل كم ${price.perKmDzd} DZD · الحد الأدنى ${price.minimumDzd} DZD',
    'Départ ${price.baseDzd} DZD · Par km ${price.perKmDzd} DZD · Minimum ${price.minimumDzd} DZD',
    'Base ${price.baseDzd} DZD · Per km ${price.perKmDzd} DZD · Minimum ${price.minimumDzd} DZD',
  ][_language];

  Widget _routeSummary(RideRoute route) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFE0F3EB),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFC6E9DB)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('routeSummary'), style: const TextStyle(
          color: _ink, fontSize: 18, fontWeight: FontWeight.w800,
        )),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 10,
          children: [
            _metric(t('distance'), '${route.kilometers.toStringAsFixed(1)} ${t('km')}'),
            _metric(t('duration'), '${route.estimatedMinutes} ${t('min')}'),
            _metric(t('fare'), _fareText(route)),
          ],
        ),
        const SizedBox(height: 10),
        if(_parcel&&_parcelWeightG!=null&&_pricing?.perKgDzd!=null&&_pricing!.allowsWeight(_parcelWeightG!))Text(
          tr('إضافة الوزن','Supplément poids','Weight fee')+': ${_pricing!.weightFee(_parcelWeightG!)} DZD'),
        if(_pricing!=null) Text(_tariffText(_pricing!),style:const TextStyle(color:Color(0xFF52645E),fontSize:12)),
        if(_pricingFailed)Text(_pricingMessage(route),style:const TextStyle(color:Color(0xFF9C382C),fontSize:12)),
        Text(t('fareNote'), style: const TextStyle(
          color: Color(0xFF52645E), fontSize: 12,
        )),
      ],
    ),
  );

  void _rebook(RiderHistoryItem item){
    if(_savingRide||_rideSaveFailed||_savedRide!=null||_signingOut||_calculatingRoute||!item.hasEndpoints||item.status.canClose||item.isParcel){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text([
        'أنهِ الطلب الحالي أولًا أو انتظر انتهاء العملية.','Terminez la demande en cours ou attendez.','Finish the current request or wait for the operation.'][_language])));
      return;
    }
    setState((){
      _homeTab=0;_bookingVisible=true;_intercity=false;
      _invalidateRoute();
      _parcel=false;
      _pickupPoint=LatLng(item.pickupLat!,item.pickupLon!);
      _destinationPoint=LatLng(item.destinationLat!,item.destinationLon!);
      _pickup.text=_formatPoint(_pickupPoint!);
      _destination.text=_formatPoint(_destinationPoint!);
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text([
      'تم استرجاع المسار. راجع السعر قبل الحجز.','Trajet restauré. Vérifiez le prix avant de réserver.','Route restored. Review the fare before booking.'][_language])));
  }

  void _setMapPoint(RidePoint target, LatLng point) {
    if (_savingRide||_rideSaveFailed) return;
    setState(() {
      _invalidateRoute();
      if (target == RidePoint.pickup) {
        _pickupPoint = point;
        _pickup.text = _formatPoint(point);
      } else {
        _destinationPoint = point;
        _destination.text = _formatPoint(point);
      }
    });
  }

  // A readable place name is UI-only. It must never change routing coordinates
  // or invalidate an already calculated route merely because a label arrived.
  void _setMapAddress(RidePoint target, LatLng point, String label) {
    if (!mounted || _savingRide || _rideSaveFailed || _signingOut) return;
    final current = target == RidePoint.pickup ? _pickupPoint : _destinationPoint;
    if (current == null || current.latitude != point.latitude ||
        current.longitude != point.longitude || label.trim().isEmpty) return;
    setState(() {
      if (target == RidePoint.pickup) {
        _pickup.text = label;
      } else {
        _destination.text = label;
      }
    });
  }

  void _clearMapPoints() {
    if (_savingRide||_rideSaveFailed) return;
    setState(() {
      _invalidateRoute();
      _pickupPoint = null;
      _destinationPoint = null;
      _pickup.clear();
      _destination.clear();
    });
  }

  void _previewRide() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: _direction,
        child: AlertDialog(
          scrollable: true,
          title: Text(t('preview')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('pickup'), style: const TextStyle(color: _green)),
              Text(_pickup.text.trim(), textDirection: _pickupPoint != null && _pickup.text == _formatPoint(_pickupPoint!) ? TextDirection.ltr : _direction),
              const SizedBox(height: 14),
              Text(t('destination'), style: const TextStyle(color: _green)),
              Text(_destination.text.trim(), textDirection: _destinationPoint != null && _destination.text == _formatPoint(_destinationPoint!) ? TextDirection.ltr : _direction),
              if (_route != null) ...[
                const SizedBox(height: 12),
                Text('${t('distance')}: ${_route!.kilometers.toStringAsFixed(1)} ${t('km')}'),
                Text('${t('duration')}: ${_route!.estimatedMinutes} ${t('min')}'),
                Text('${t('fare')}: ${_fareText(_route!)}', style: const TextStyle(
                  color: _green, fontWeight: FontWeight.bold,
                )),
              ],
              const SizedBox(height: 14),
              Text(t('payment')),
              const SizedBox(height: 14),
              Text(t('demo'), style: const TextStyle(color: Colors.black54)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(t('close')),
            ),
          ],
        ),
      ),
    );
  }

  void _openAccount()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeligoAccountPage(language:_language)));
  void _openServices()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'rider')));
  Widget _flowBookingBar(){
    final route=_route;
    final canCalculate=widget.apiKey.trim().isNotEmpty&&_pickupPoint!=null&&_destinationPoint!=null&&
      !_calculatingRoute&&!_savingRide&&_savedRide==null;
    final canConfirm=route!=null&&!_savingRide&&!_pricingFailed&&_parcelValid&&_estimate(_pricing,route)!=null;
    final needsQuote=route==null||_pricingFailed;
    final label=needsQuote?(_calculatingRoute?t('calculating'):t('calculate')):
      _savingRide?t('savingTestRide'):_parcel?tr('تأكيد طلب الطرد','Commander le colis','Confirm parcel'):
        tr('تأكيد الرحلة','Confirmer la course','Confirm ride');
    return Material(color:Colors.white,elevation:4,child:SafeArea(top:false,child:Padding(
      padding:const EdgeInsets.fromLTRB(14,8,14,10),
      child:FilledButton(
        key:ValueKey(needsQuote?'calculate-route':'save-test-ride'),
        onPressed:needsQuote?(canCalculate?_calculateRoute:null):(canConfirm?_saveTestRide:null),
        child:Row(children:[
          if(_calculatingRoute||_savingRide)const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2))
          else const Icon(Icons.arrow_forward_rounded),
          const SizedBox(width:10),
          Expanded(child:Text(label,maxLines:2,overflow:TextOverflow.ellipsis)),
          if(route!=null&&!needsQuote)Text(_fareText(route),style:const TextStyle(fontWeight:FontWeight.w800)),
        ]),
      ),
    )));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _direction,
      child: Scaffold(
        drawer: Builder(builder:(drawerContext)=>DeligoPremiumDrawer(language:_language, children:[
          DeligoMenuItem(icon:Icons.home_outlined,title:tr('الرئيسية','Accueil','Home'),onTap:(){Navigator.of(drawerContext).pop();_showHome();}),
          if(widget.authenticated)...[
            DeligoMenuItem(icon:Icons.history_rounded,title:tr('طلباتي','Mes demandes','My requests'),onTap:(){Navigator.of(drawerContext).pop();setState(()=>_homeTab=1);}),
            DeligoMenuItem(icon:Icons.restaurant_menu_outlined,title:tr('المطاعم والطعام','Restaurants et repas','Restaurants & food'),onTap:_savingRide||_rideSaveFailed||_signingOut?null:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>FoodCatalogPage(language:_language)));}),
            DeligoMenuItem(icon:Icons.grid_view_rounded,title:tr('جميع الخدمات','Tous les services','All services'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:_language,role:'rider')));}),
            DeligoMenuItem(icon:Icons.person_outline,title:tr('حسابي','Mon compte','My account'),onTap:(){Navigator.of(drawerContext).pop();Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeligoAccountPage(language:_language)));}),
            const Divider(),
            DeligoPhoneNotificationsTile(language:_language),
            AccountConnectionStatus(connected:t('profileConnected'),loading:t('profileLoading'),failed:t('profileFailed'),retry:t('retry')),
            SupportCenterButton(language:_language),
          ],
          DeligoUpdateButton(language:_language,role:'rider'),
          DeligoLanguageTile(language:_language,onChanged:(v)=>setState(()=>_language=v)),
          if(widget.authenticated)DeligoMenuItem(icon:Icons.logout_rounded,title:t('logout'),onTap:_signingOut||_savingRide?null:(){Navigator.of(drawerContext).pop();_signOut();}),
        ])),
        bottomNavigationBar: widget.authenticated&&_homeTab==0&&_bookingVisible&&_savedRide==null?_flowBookingBar():widget.authenticated?Material(
          color:Colors.white,elevation:3,
          borderRadius:const BorderRadius.vertical(top:Radius.circular(24)),
          clipBehavior:Clip.antiAlias,child:SafeArea(top:false,child:Row(children:[
            Expanded(child:MarketNavCell(label:tr('الرئيسية','Accueil','Home'),icon:Icons.home_outlined,active:_homeTab==0,onTap:_showHome)),
            Expanded(child:MarketNavCell(label:tr('نشاطي','Activité','Activity'),icon:Icons.history_rounded,active:_homeTab==1,onTap:()=>setState(()=>_homeTab=1))),
            Expanded(child:NotificationBell(role:'rider',language:_language,navLabel:tr('إشعارات','Notifications','Notices'))),
            Expanded(child:MarketNavCell(label:tr('حسابي','Compte','Account'),icon:Icons.person_outline,active:false,onTap:_openAccount)),
          ]))):null,
        appBar: AppBar(
          backgroundColor: marketSky,surfaceTintColor: Colors.transparent,
          leading:widget.authenticated&&_homeTab==0&&_bookingVisible?BackButton(onPressed:_showHome):null,
          title:widget.authenticated&&(_homeTab==1||_bookingVisible)
            ?Text(_homeTab==1?tr('نشاطي','Activité','Activity'):_parcel?tr('إرسال طرد','Envoyer un colis','Send a parcel'):
                _intercity?tr('بين الولايات','Interwilaya','Intercity'):tr('رحلتك','Votre trajet','Your trip'),
                style:const TextStyle(fontWeight:FontWeight.w800))
            :const DeligoBrandTitle(),
          actions:[
            if(widget.authenticated)IconButton(onPressed:_openAccount,tooltip:tr('حسابي','Mon compte','My account'),icon:const CircleAvatar(radius:18,backgroundColor:Colors.white,foregroundColor:deligoGreen,child:Icon(Icons.person_outline_rounded,size:23))),
            if(widget.authenticated)PushTestButton(language:_language,role:'rider',showControl:false),
            if(!widget.authenticated)PopupMenuButton<int>(
              tooltip:t('language'),icon:const Icon(Icons.language_rounded,color:_green),
              initialValue:_language,onSelected:(value)=>setState(()=>_language=value),
              itemBuilder:(_)=>const [
                PopupMenuItem(value:0,child:Text('العربية')),PopupMenuItem(value:1,child:Text('Français')),PopupMenuItem(value:2,child:Text('English')),
              ]),
            const SizedBox(width:8),
          ],
        ),
        body: IndexedStack(index:widget.authenticated?(_homeTab==1?2:(_bookingVisible?1:0)):1,children:[
          if(widget.authenticated)SafeArea(child:RiderMarketHome(
            language:_language,onRide:()=>_openBooking(false),onFood:_bookingLocked?null:_openFood,
            onParcel:()=>_openBooking(true),onIntercity:()=>_openBooking(false,intercity:true),
            onErrands:_bookingLocked?null:()=>_openSpecial('errands'),onReserve:_bookingLocked?null:()=>_openSpecial('hourly'),
            onAll:_openServices,onHome:()=>_openFavorite('home'),onWork:()=>_openFavorite('work'),
            homeLabel:_homePlaces['home']?.label,workLabel:_homePlaces['work']?.label,
            pickupLabel:_pickupPoint==null?null:_pickup.text,
            mapPreview:_homeTab==0&&!_bookingVisible&&widget.apiKey.trim().isNotEmpty
              ?FlowMapPreview(language:_language,onOpen:()=>_openBooking(false),apiKey:widget.apiKey,point:_pickupPoint):null,
          ))else const SizedBox.shrink(),
          SafeArea(
          child: Scrollbar(
            controller: _pageScrollController,
            thumbVisibility: kIsWeb,
            trackVisibility: kIsWeb,
            interactive: true,
            thickness: 10,
            radius: const Radius.circular(12),
            scrollbarOrientation: ScrollbarOrientation.right,
            child: SingleChildScrollView(
              controller: _pageScrollController,
              padding: widget.authenticated?const EdgeInsets.only(bottom:24):const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if(!widget.authenticated)...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal:16,vertical:12),
                        decoration: deligoHeroDecoration,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if(!widget.authenticated)...[Text(t('welcome'), style: const TextStyle(color: Color(0xFFBCE8DB))),const SizedBox(height: 7),],
                            Text(t('headline'), style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            )),
                            if(!widget.authenticated)...[const SizedBox(height: 8),Text(t('intro'), style: const TextStyle(fontSize:16,color:Colors.white)),],
                          ],
                        ),
                      ),
                      const SizedBox(height:12),
                      if(!widget.authenticated)...[Text(t('services'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w700,color:_ink)),const SizedBox(height:8),],
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _ServiceCard(
                            icon: Icons.directions_car_rounded,
                            title: t('ride'),
                            subtitle: t('rideDesc'),
                            active: !_parcel,
                            onTap:()=>_chooseService(false),
                          )),
                          const SizedBox(width: 12),
                          Expanded(child: _ServiceCard(
                            icon: Icons.inventory_2_outlined,
                            title: t('parcel'),
                            subtitle: tr('أرسل طردًا','Envoyer un colis','Send a parcel'),
                            active: _parcel,
                            onTap:()=>_chooseService(true),
                          )),
                        ],
                      ),
                      // DELIGO40: specialist services and food are routed through the drawer.
                      if(_parcel)...[const SizedBox(height:16),_parcelInputs()],
                      const SizedBox(height: 26),
                      ],
                      RideMap(
                        immersive:widget.authenticated,
                        autoLocate: widget.authenticated && _savedRide == null,
                        language: _language,
                        canEdit: !_savingRide && !_rideSaveFailed && !_signingOut,
                        apiKey: widget.apiKey,
                        title: t('mapTitle'),
                        instructions: t('mapInstructions'),
                        missingKey: t('mapNoKey'),
                        pickupLabel: t('pickup'),
                        destinationLabel: t('destination'),
                        clearLabel: t('mapClear'),
                        tileError: t('mapError'),
                        pickup: _pickupPoint,
                        destination: _destinationPoint,
                        routeSegments: _route?.segments ?? const [],
                        onPointSelected: _setMapPoint,
                        onAddressResolved: _setMapAddress,
                        favoriteOwner: widget.authenticated ? Supabase.instance.client.auth.currentUser?.id : null,
                        onClear: _clearMapPoints,
                      ),
                      if(widget.authenticated)...[
                        ReleaseAnnouncement(language:_language),
                        if(_parcel)Padding(padding:const EdgeInsets.all(12),child:_parcelInputs()),
                        if(_intercity)Padding(padding:const EdgeInsets.all(12),child:Text(tr(
                          'تطبق تعريفة الرحلة الحالية حتى 500 كم.','Tarif course actuel, jusqu’à 500 km.','Current ride tariff, up to 500 km.'))),
                      ],
                      Padding(padding:widget.authenticated?const EdgeInsets.symmetric(horizontal:14):EdgeInsets.zero,
                        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                      if (widget.apiKey.trim().isNotEmpty) ...[
                        const SizedBox(height: 14),
                        if(!widget.authenticated)FilledButton.icon(
                          key: const ValueKey('calculate-route'),
                          onPressed: _pickupPoint != null && _destinationPoint != null && !_calculatingRoute && !_savingRide && _savedRide == null
                              ? _calculateRoute : null,
                          icon: _calculatingRoute
                              ? const SizedBox(
                                  width: 18, height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.alt_route_rounded),
                          label: Text(_calculatingRoute ? t('calculating') : t('calculate')),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            backgroundColor:widget.authenticated?deligoGreen:null,
                            foregroundColor:widget.authenticated?Colors.white:null,
                            shape:widget.authenticated?RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)):null,
                          ),
                        ),
                        if (_pickupPoint == null || _destinationPoint == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(t('selectBoth'), textAlign: TextAlign.center),
                          ),
                        if (_routeIssue != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(t(_routeIssue!.name), style: const TextStyle(color: Color(0xFF9C382C))),
                          ),
                        if (_route != null) ...[
                          const SizedBox(height: 12),
                          _routeSummary(_route!),
                          if(widget.authenticated&&!_parcel)Card(color:const Color(0xFFDDF8EE),child:ListTile(
                            leading:Image.asset('assets/deligo_launch/ride.png',width:78,height:44,fit:BoxFit.contain),
                            title:Text(tr('التعريفة المتاحة','Tarif disponible','Available fare'),style:const TextStyle(fontWeight:FontWeight.w800)),
                            subtitle:Text(tr('السعر حسب تعريفة المدير','Tarif défini par le gestionnaire','Admin-defined fare')),
                            trailing:Text(_fareText(_route!),style:const TextStyle(fontWeight:FontWeight.w800,color:deligoInk)),
                          )),
                          if(widget.authenticated)Card(child:ListTile(leading:const Icon(Icons.payments_outlined,color:deligoGreen),title:Text(t('payment')))),
                          if (widget.authenticated) ...[
                            const SizedBox(height: 12),
                            if (_savedRide != null)
                              _savedRideCard(_savedRide!),
                            if (_rideSaveFailed)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(t('saveRideFailed'), style: const TextStyle(color: Color(0xFF9C382C))),
                              ),
                            if (_savedRide == null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(t('saveTestNote'),
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF52645E))),
                              ),
                          ],
                        ],
                      ],
                      if(!widget.authenticated)...[
                      const SizedBox(height: 20),
                      Form(
                        key: _form,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: const Color(0xFFE0E8E3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(t('plan'), style: const TextStyle(
                                color: _ink, fontSize: 22, fontWeight: FontWeight.w800,
                              )),
                              const SizedBox(height: 18),
                              TextFormField(
                                key: const ValueKey('pickup'),
                                controller: _pickup,
                                readOnly: true,
                                enabled: !_savingRide&&!_rideSaveFailed,
                                textDirection: _pickupPoint != null && _pickup.text == _formatPoint(_pickupPoint!) ? TextDirection.ltr : _direction,
                                onChanged: (_) {
                                  if (_pickupPoint != null) {
                                    setState(() {
                                      _pickupPoint = null;
                                      _invalidateRoute();
                                    });
                                  }
                                },
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  labelText: t('pickup'),
                                  filled: true,
                                  fillColor: _paper,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide.none,
                                  ),
                                  prefixIcon: const Icon(Icons.my_location_rounded, color: _green),
                                ),
                                validator: (value) => _pickupPoint == null
                                    ? t('required') : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('destination'),
                                controller: _destination,
                                readOnly: true,
                                enabled: !_savingRide&&!_rideSaveFailed,
                                textDirection: _destinationPoint != null && _destination.text == _formatPoint(_destinationPoint!) ? TextDirection.ltr : _direction,
                                onChanged: (_) {
                                  if (_destinationPoint != null) {
                                    setState(() {
                                      _destinationPoint = null;
                                      _invalidateRoute();
                                    });
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: t('destination'),
                                  filled: true,
                                  fillColor: _paper,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide.none,
                                  ),
                                  prefixIcon: const Icon(Icons.location_on_outlined, color: _green),
                                ),
                                validator: (value) {
                                  if (_destinationPoint == null) return t('required');
                                  if (_pickupPoint != null &&
                                      _pickupPoint!.latitude == _destinationPoint!.latitude &&
                                      _pickupPoint!.longitude == _destinationPoint!.longitude) return t('different');
                                  return null;
                                },
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  const Icon(Icons.payments_outlined, color: _green),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(t('payment'))),
                                ],
                              ),
                              const SizedBox(height: 20),
                              FilledButton(
                                onPressed: _previewRide,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(54),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(t('preview'), style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700,
                                )),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(t('demo'), textAlign: TextAlign.center, style: const TextStyle(
                        color: Colors.black54, fontSize: 13,
                      )),
                      ],
                      ])),
                    ],
                  ),
                ),
              ),
            ),
                    ),
        ),
        if(widget.authenticated)SafeArea(child:ListView(primary:false,padding:const EdgeInsets.all(16),children:[
          RideHistoryPanel(
                          onRebook:_rebook,
                          language: _language, latestSavedId: _savedRide?.id, apiKey: widget.apiKey,
                          onRideClosed: (id) {
                            if (!mounted || _savedRide?.id != id) return;
                            // Release the old idempotency key only after terminal server history.
                            // Same route can now be booked again with explicit confirmation.
                            setState(() {
                              _savedRide = null;
                              _clientRequestId = null;
                              _rideSaveFailed = false;
                            });
                          },
                        ),
        ])) else const SizedBox.shrink(),
        ]),
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(onTap:onTap,borderRadius:BorderRadius.circular(18),child:Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: active ? deligoMidnight : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: active ? _green : const Color(0xFFE0E8E3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children:[
            Container(width:44,height:44,decoration:BoxDecoration(
              color:active?const Color(0xFFCAE9D9):const Color(0xFFF0F5F1),borderRadius:BorderRadius.circular(15)),
              child:Icon(icon,size:29,color:active?_green:const Color(0xFF52645E))),
            const Spacer(),
            if(active)const Icon(Icons.check_circle_rounded,color:Colors.white,size:20),
          ]),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(
            color: active?Colors.white:_ink, fontSize: 16, fontWeight: FontWeight.w800,
          )),
          const SizedBox(height: 6),
          Text(subtitle, style: TextStyle(color: active?Colors.white70:const Color(0xFF52645E), fontSize: 13)),
        ],
      ),
    ));
  }
}

/// Small, real service launcher; no placeholder request data.
