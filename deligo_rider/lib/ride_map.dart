import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'map_appearance.dart';
import 'deligo_gps.dart';
import 'address_service.dart';
import 'place_search.dart';

enum RidePoint { pickup, destination }

/// Interactive map using Geoapify's OSM Carto raster tiles.
/// The initial camera is an Algeria overview; never a fabricated GPS pin.
class RideMap extends StatefulWidget {
  const RideMap({
    super.key,
    this.language=0,
    this.canEdit=true,
    this.autoLocate=false,
    this.immersive=false,
    this.header,
    this.services,
    this.favoriteOwner,
    this.onAddressResolved,
    required this.apiKey,
    required this.title,
    required this.instructions,
    required this.missingKey,
    required this.pickupLabel,
    required this.destinationLabel,
    required this.clearLabel,
    required this.tileError,
    required this.pickup,
    required this.destination,
    required this.routeSegments,
    required this.onPointSelected,
    required this.onClear,
  });

  final int language;
  final bool canEdit;
  final bool autoLocate, immersive;
  final Widget? header, services;
  final String? favoriteOwner;
  final void Function(RidePoint,LatLng,String)? onAddressResolved;
  final String apiKey;
  final String title;
  final String instructions;
  final String missingKey;
  final String pickupLabel;
  final String destinationLabel;
  final String clearLabel;
  final String tileError;
  final LatLng? pickup;
  final LatLng? destination;
  final List<List<LatLng>> routeSegments;
  final void Function(RidePoint, LatLng) onPointSelected;
  final VoidCallback onClear;

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> with WidgetsBindingObserver {
  static const _green = Color(0xFF075F54);
  static const _ink = Color(0xFF15332F);
  static const _overview = LatLng(28.5, 2.6);
  final MapController _mapController = MapController();
  RidePoint _target = RidePoint.pickup;
  bool _ready = false;  bool _showTileError = false;
  int _mapTileRevision = 0;
  bool _mapBright = true;
  String? _mapDiagnostic;
  void _reportDeligoTileDiagnostic(String code) {
    final revision = _mapTileRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _mapTileRevision && _mapDiagnostic != code) {
        setState(() => _mapDiagnostic = code);
      }
    });
  }
  bool _locating = false;
  bool _autoAttempted = false;
  bool _resumeRetry = false;
  bool _manualPickup = false;
  int _locationGeneration = 0;
  String? _locationStatus;
  int? _locationAccuracy;
  Position? _gpsCandidate;
  Timer? _gpsCandidateExpiry;
  void _clearGpsCandidate() {
    _gpsCandidateExpiry?.cancel();
    _gpsCandidateExpiry = null;
    _gpsCandidate = null;
  }
  void _showGpsCandidate(Position candidate) {
    if (!deligoCanPreview(candidate, DateTime.now())) return;
    final previous = _gpsCandidate;
    final first = previous == null;
    if (previous != null && deligoCanPreview(previous, DateTime.now()) &&
        previous.accuracy < candidate.accuracy) return;
    final remaining = deligoMaxFixAge - DateTime.now().difference(candidate.timestamp).abs();
    _clearGpsCandidate();
    setState(() {
      _gpsCandidate = candidate;
      _locationStatus = 'accuracy';
      _locationAccuracy = candidate.accuracy.ceil();
      if (first) _target = RidePoint.pickup;
    });
    if (_ready && (previous == null || candidate.accuracy * 2 < previous.accuracy)) {
      final zoom = candidate.accuracy <= 300 ? 15.0 : candidate.accuracy <= 1000 ? 13.0 : 10.0;
      _mapController.move(LatLng(candidate.latitude, candidate.longitude), zoom);
    }
    _gpsCandidateExpiry = Timer(remaining, () {
      if (mounted && identical(_gpsCandidate, candidate)) {
        // Keep the proposed point available for manual confirmation; do not
        // present an old reading as the current device location.
        setState(() { _locationStatus = 'preview_aged'; });
      }
    });
  }
  void _confirmGpsCandidate() {
    final p = _gpsCandidate;
    if (!widget.canEdit || p == null) return;
    if (!deligoCanPreview(p, p.timestamp)) {
      setState(() { _clearGpsCandidate(); _locationStatus = 'stale'; });
      return;
    }
    final fresh=deligoCanPreview(p, DateTime.now());
    // This is an explicit map selection, not an automatic current GPS fix.
    _target = RidePoint.pickup;
    _pick(LatLng(p.latitude, p.longitude));
    if (mounted) {
      setState(() {
        _locationStatus = fresh?'confirmed_approximate':'confirmed_manual';
        _locationAccuracy = p.accuracy.ceil();
      });
    }
  }
  final _labels=<RidePoint,String>{};
  final _labelPoints=<RidePoint,LatLng>{};
  final _reverseTimers=<RidePoint,Timer>{};
  final _reverseGeneration=<RidePoint,int>{};
  LatLng? _point(RidePoint target)=>target==RidePoint.pickup?widget.pickup:widget.destination;
  bool _samePoint(LatLng? a,LatLng? b)=>a!=null&&b!=null&&
    a.latitude==b.latitude&&a.longitude==b.longitude;
  void _cancelReverse(RidePoint target){
    _reverseTimers.remove(target)?.cancel();
    _reverseGeneration[target]=(_reverseGeneration[target]??0)+1;
  }
  void _clearLabels(){
    for(final target in RidePoint.values)_cancelReverse(target);
    _labels.clear();_labelPoints.clear();
  }
  void _rememberPoint(RidePoint target,LatLng point,{String? label}){
    _cancelReverse(target);_labelPoints[target]=point;
    if(label==null){_labels.remove(target);}else{_labels[target]=label;}
  }
  void _queueReverse(RidePoint target,LatLng point){
    _rememberPoint(target,point);
    if(widget.apiKey.trim().isEmpty||!PlaceResult.validPoint(point))return;
    final generation=_reverseGeneration[target],language=widget.language;
    _reverseTimers[target]=Timer(const Duration(milliseconds:550),()async{
      String? label;
      try{
        label=await GeoapifyAddressService(apiKey:widget.apiKey).reverse(point,language);
      }catch(_){return;} // Coordinates/manual selection remain usable.
      if(!mounted||_reverseGeneration[target]!=generation||!_samePoint(_point(target),point)||
        !widget.canEdit||label==null||label.isEmpty)return;
      // Approximate readable label only; never replace the chosen coordinates.
      final display=tr('قرب $label','Près de $label','Near $label');
      setState(()=>_labels[target]=display);
      widget.onAddressResolved?.call(target,point,display);
    });
  }
  void _choosePlace(PlaceResult place){
    if(!widget.canEdit)return;
    final target=_target;
    if(target==RidePoint.pickup){
      _manualPickup=true;
      _locationGeneration++;
    }
    setState((){
      if(target==RidePoint.pickup){_clearGpsCandidate();_locationStatus=null;_locationAccuracy=null;}
      _rememberPoint(target,place.point,label:place.label);
      if(target==RidePoint.pickup)_target=RidePoint.destination;
    });
    widget.onPointSelected(target,place.point);
    widget.onAddressResolved?.call(target,place.point,place.label);
    if(_ready)_mapController.move(place.point,15);
  }
  Widget _selectedLabel(RidePoint target,String name){
    final label=_labels[target];
    return label==null?const SizedBox.shrink():Padding(
      padding:const EdgeInsets.symmetric(vertical:3),
      child:Text('$name: $label',maxLines:2,overflow:TextOverflow.ellipsis,
        style:const TextStyle(fontSize:13,color:_ink)),
    );
  }
  bool get _gpsSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  String tr(String ar,String fr,String en) => [ar,fr,en][widget.language];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoPickup());
  }

  void _autoPickup() {
    if (!mounted || (_autoAttempted && !_resumeRetry) || _manualPickup || _locating ||
        !widget.autoLocate || !_gpsSupported || !widget.canEdit || widget.pickup != null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final retry=_resumeRetry;
    _resumeRetry=false;
    _autoAttempted = true;
    // Do not select the destination until pickup has actually been selected.
    unawaited(_useGpsPickup(automatic:true,requestPermission:!retry));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ignore a late result after leaving the screen/app. Permission dialogs
    // may emit inactive; do not cancel solely on inactive.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if(_autoAttempted&&!_manualPickup&&widget.pickup==null&&(_locating||_locationStatus=='service'))_resumeRetry=true;
      _locationGeneration++;
      if (mounted) setState(_clearGpsCandidate);
      for(final target in RidePoint.values)_cancelReverse(target);
    } else if (state == AppLifecycleState.resumed) {
      _autoPickup();
    }
  }

  bool _currentLocation(int generation) =>
      mounted && generation == _locationGeneration && widget.canEdit;

  Future<void> _useGpsPickup({bool automatic=false,bool requestPermission=true}) async {
    if (!_gpsSupported || !widget.canEdit || _locating) return;
    if (automatic && (_manualPickup || widget.pickup != null)) return;
    _autoAttempted = true;
    final generation = ++_locationGeneration;
    setState(() { _clearGpsCandidate(); _locating = true; _locationStatus = null; _locationAccuracy = null; });
    String? issue;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        issue = 'service';
        return;
      }
      if (!_currentLocation(generation)) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!_currentLocation(generation)) return;
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
        issue = 'permission';
        return;
      }
      final p = await deligoReadGps(isActive: () => _currentLocation(generation),
        primaryBudget: const Duration(seconds: 10),
        fallbackBudget: const Duration(seconds: 8),
        onPreview: (candidate) {
          if (_currentLocation(generation)) _showGpsCandidate(candidate);
        });
      if (!_currentLocation(generation)) return;
      final point = LatLng(p.latitude, p.longitude);
      // Automatic GPS sets only pickup, never submits a ride.
      // A manually selected pickup always invalidates the outstanding fix.
      setState(() {
        _clearGpsCandidate();
        _locating = false;
        _locationStatus = 'selected';
        _locationAccuracy = p.accuracy.ceil();
        _target = RidePoint.destination;
      });
      widget.onPointSelected(RidePoint.pickup, point);
      _queueReverse(RidePoint.pickup,point);
      if (_ready && widget.destination == null) _mapController.move(point, 16);
    } on DeligoGpsFailure catch (error) {
      issue = error.code;
      if (_currentLocation(generation)) {
        final candidate = error.preview;
        if (candidate != null) _showGpsCandidate(candidate);
        _locationAccuracy = _gpsCandidate?.accuracy.ceil() ?? error.accuracyMeters;
      }
    } on LocationServiceDisabledException {
      issue = 'service';
    } on PermissionDeniedException {
      issue = 'permission';
    } on TimeoutException {
      issue = 'timeout';
    } catch (_) {
      issue = 'failed';
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
          if (_currentLocation(generation) && issue != null) {
            final candidate=_gpsCandidate;
            _locationStatus = candidate==null?issue:
              deligoCanPreview(candidate,DateTime.now())?'accuracy':'preview_aged';
          }
        });
        if(_resumeRetry&&WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)_autoPickup();
      }
    }
  }

  String _gpsMessage(String code) => switch (code) {
    'selected' => tr('تم تحديد نقطة الانطلاق • دقة تقريبية $_locationAccuracy م',
      'Départ défini • précision estimée $_locationAccuracy m',
      'Pickup selected • estimated accuracy $_locationAccuracy m'),
    'service' => tr('فعّل الموقع في هاتفك.', 'Activez la localisation.', 'Enable location on your phone.'),
    'permission' => tr('اسمح بالموقع الدقيق أثناء استخدام Deligo من إعدادات الهاتف.',
      'Autorisez la position précise pendant l’utilisation de Deligo.',
      'Allow precise location while using Deligo in Android settings.'),
    'accuracy' => tr('تم العثور على موقع تقريبي • الدقة المقدّرة ${_locationAccuracy ?? "—"} م. تحقق من العلامة وأكد الانطلاق أو عدّله.',
      'Position approximative • précision ${_locationAccuracy ?? "—"} m. Vérifiez et confirmez ou corrigez le départ.',
      'Approximate location • estimated accuracy ${_locationAccuracy ?? "—"} m. Verify and confirm or adjust pickup.'),
    'stale' => tr('لم نحصل على موقع حديث. أعد تحديد الموقع أو اختر الانطلاق على الخريطة.',
      'Position non récente. Relancez la localisation ou choisissez le départ.',
      'No fresh location. Retry or select pickup on the map.'),
    'outside' => tr('الموقع خارج نطاق الخدمة التجريبية. اختر نقطة الانطلاق في النطاق.',
      'Position hors zone de test. Choisissez un départ dans la zone.',
      'Location is outside the test area. Select pickup within the area.'),
    'invalid_location' => tr('قراءة GPS غير صالحة. أعد المحاولة.',
      'Position GPS non valide. Réessayez.', 'Invalid GPS reading. Try again.'),
    'preview_aged' => tr('آخر موقع تقريبي لم يعد حديثًا. تحقق من العلامة واخترها يدويًا أو أعد تحديد موقعك.',
      'Dernière position approximative non récente. Vérifiez le repère ou relancez le GPS.',
      'Last approximate location is no longer fresh. Check the marker or locate again.'),
    'confirmed_manual' => tr('تم اختيار نقطة الانطلاق يدويًا على الخريطة.',
      'Départ choisi manuellement sur la carte.', 'Pickup selected manually on the map.'),
    'confirmed_approximate' => tr('تم تأكيد نقطة الانطلاق التقريبية • دقة $_locationAccuracy م',
      'Départ approximatif confirmé • précision $_locationAccuracy m',
      'Approximate pickup confirmed • accuracy $_locationAccuracy m'),
    'unavailable' => tr('تعذر الحصول على قراءة GPS. تحقق من إذن الموقع الدقيق ثم أعد المحاولة.',
      'GPS indisponible. Vérifiez l’autorisation de localisation précise.',
      'GPS unavailable. Check precise location permission and retry.'),
    'timeout' => tr('انتهت مهلة تحديد الموقع. جرّب في مكان مفتوح.',
      'Délai de localisation dépassé. Réessayez à ciel ouvert.', 'Location timed out. Try outdoors.'),
    _ => tr('تعذر تحديد الموقع. يمكنك الاختيار على الخريطة.',
      'Position indisponible. Choisissez sur la carte.', 'Could not get location. Select a point on the map.'),
  };

  Widget _gpsControl() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        key: const ValueKey('pickup-gps'),
        onPressed: widget.canEdit && !_locating ? () => _useGpsPickup() : null,
        icon: _locating
          ? const SizedBox(width: 18,height:18,child:CircularProgressIndicator(strokeWidth:2))
          : const Icon(Icons.my_location),
        label: Text(_locating ? tr('جارٍ تحديد الموقع…','Localisation…','Locating…')
          : tr('استخدم موقعي الحالي للانطلاق','Utiliser ma position pour le départ','Use my location for pickup')),
      ),
      if (_locationStatus != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_gpsMessage(_locationStatus!),
            style: TextStyle(fontSize: 13,color: _locationStatus == 'selected' || _locationStatus == 'confirmed_approximate' || _locationStatus == 'confirmed_manual' ? _green : const Color(0xFF9C382C))),
        ),
      if (_gpsCandidate != null && widget.canEdit) ...[
        const SizedBox(height: 6),
        Text(tr('تحقق من العلامة البرتقالية على الخريطة قبل التأكيد.',
          'Vérifiez le repère orange sur la carte avant de confirmer.',
          'Check the orange marker on the map before confirming.')),
        OutlinedButton.icon(
          onPressed: _confirmGpsCandidate,
          icon: const Icon(Icons.check_circle_outline),
          label: Text(tr('تأكيد الموقع التقريبي','Confirmer la position approximative','Confirm approximate pickup')),
        ),
      ],
    if (_locationStatus == 'permission' || _locationStatus == 'service')
        TextButton.icon(
          onPressed: () async {
            _resumeRetry = true;
            try {
              if (_locationStatus == 'permission') {
                await Geolocator.openAppSettings();
              } else {
                await Geolocator.openLocationSettings();
              }
            } catch (_) { /* Manual pickup remains available. */ }
          },
          icon: const Icon(Icons.settings_outlined),
          label: Text(tr('إعدادات الموقع','Réglages de localisation','Location settings')),
        ),
    ],
  );

  void _pick(LatLng point) {
    if (!widget.canEdit) return;
    // Manual pickup always wins over an outstanding GPS read.
    final target=_target;
    if(target==RidePoint.pickup){
      _manualPickup=true;
      _locationGeneration++;
      setState(() { _clearGpsCandidate(); _locationStatus = null; _locationAccuracy = null; });
    }
    widget.onPointSelected(target, point);
    _queueReverse(target,point);
    if (target == RidePoint.pickup) {
      setState(() => _target = RidePoint.destination);
    }
  }

  void _zoom(double delta) {
    if (!_ready) return;
    final camera = _mapController.camera;
    final next = (camera.zoom + delta).clamp(4.0, 18.0).toDouble();
    _mapController.move(camera.center, next);
  }

  @override
  void didUpdateWidget(covariant RideMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    for(final target in RidePoint.values){
      final remembered=_labelPoints[target];
      if(remembered!=null&&!_samePoint(remembered,_point(target))){
        _cancelReverse(target);_labelPoints.remove(target);_labels.remove(target);
      }
      if(!widget.canEdit && oldWidget.canEdit)_cancelReverse(target);
    }
    if (widget.autoLocate && (!oldWidget.autoLocate || (!oldWidget.canEdit && widget.canEdit))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _autoPickup());
    }
    if (_locating && (!widget.canEdit || oldWidget.pickup != widget.pickup)) {
      _locationGeneration++;
    }
    if (!widget.canEdit || oldWidget.pickup != widget.pickup) _clearGpsCandidate();
    if (oldWidget.pickup != null && widget.pickup == null) {
      _locationStatus = null;
      _locationAccuracy = null;
    }
    if (!identical(oldWidget.routeSegments, widget.routeSegments) &&
        widget.routeSegments.isNotEmpty) {
      final route = widget.routeSegments;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_ready || !identical(route, widget.routeSegments)) return;
        final points = <LatLng>[
          for (final segment in route) ...segment,
          if (widget.pickup != null) widget.pickup!,
          if (widget.destination != null) widget.destination!,
        ];
        if (points.length >= 2) {
          _mapController.fitCamera(CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(points),
            padding: const EdgeInsets.fromLTRB(30, 44, 55, 44),
            maxZoom: 16,
          ));
        }
      });
    }
  }

  @override
  void dispose() {
    _locationGeneration++;
    _clearGpsCandidate();
    _clearLabels();
    WidgetsBinding.instance.removeObserver(this);
    _mapController.dispose();
    super.dispose();
  }

  // Report a short, non-secret diagnostic only; never print the tile URL/key.
  void _onTileError() {
    if (_showTileError || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_showTileError) {
        setState(() => _showTileError = true);
      }
    });
  }

  Widget _marker(IconData icon, Color color, String label) => Semantics(
    label: label,
    child: Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
      ),
      child: Icon(icon, color: Colors.white, size: 22),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final key = widget.apiKey.trim();
    final hasKey = key.isNotEmpty;
    final map = ClipRRect(
              borderRadius: BorderRadius.circular(widget.immersive ? 0 : 15),
              child: SizedBox(
                height: widget.immersive ? (MediaQuery.sizeOf(context).height * .40).clamp(260.0,400.0).toDouble() : 340,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: FlutterMap(
                          mapController: _mapController,
                          options: MapOptions(
                            initialCenter: widget.pickup ?? widget.destination ?? _overview,
                            initialZoom: widget.pickup == null && widget.destination == null ? 5.0 : 16.0,
                            minZoom: 4.0,
                            maxZoom: 18.0,
                            onMapReady: () {
                              _ready = true;
                              final pickup = widget.pickup;
                              if (pickup != null) {
                                _mapController.move(pickup, 16);
                              } else if (_gpsCandidate != null) {
                                final p = _gpsCandidate!;
                                _mapController.move(LatLng(p.latitude, p.longitude),
                                  p.accuracy <= 300 ? 15.0 : p.accuracy <= 1000 ? 13.0 : 10.0);
                              }
                            },
                            onTap: (_, point) => _pick(point),
                          ),
                          children: [                            deligoTileLayer(geoapifyKey:key,bright:_mapBright,revision:_mapTileRevision,onDiagnostic:_reportDeligoTileDiagnostic,
                              packageName:'dz.deligo.deligo_rider',onError:_onTileError),
                            if (widget.routeSegments.isNotEmpty)
                              PolylineLayer(
                                polylines: [
                                  for (final segment in widget.routeSegments)
                                    Polyline(
                                      points: segment,
                                      strokeWidth: 5,
                                      color: widget.immersive?const Color(0xFF00866A):const Color(0xFF075F54),
                                      borderStrokeWidth: 2,
                                      borderColor: Colors.white,
                                    ),
                                ],
                              ),
                            MarkerLayer(
                              markers: [
                                if (_gpsCandidate != null)
                                  Marker(
                                    point: LatLng(_gpsCandidate!.latitude, _gpsCandidate!.longitude),
                                    width: 38,
                                    height: 38,
                                    child: _marker(Icons.my_location_rounded, Colors.orange.shade800,
                                      tr('موقع تقريبي','Position approximative','Approximate location')),
                                  ),
                                if (widget.pickup != null)
                                  Marker(
                                    point: widget.pickup!,
                                    width: 38,
                                    height: 38,
                                    child: _marker(
                                      Icons.my_location_rounded, widget.immersive&&_locationStatus=='selected'?const Color(0xFF1675EE):_green,
                                      widget.pickupLabel,
                                    ),
                                  ),
                                if (widget.destination != null)
                                  Marker(
                                    point: widget.destination!,
                                    width: 38,
                                    height: 38,
                                    child: _marker(
                                      Icons.location_on_rounded,
                                      const Color(0xFFC14B3F),
                                      widget.destinationLabel,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (widget.immersive && widget.header != null)
                        Positioned(top:8,left:12,right:12,
                          child:Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:widget.header!)),
                      if(widget.immersive&&_gpsSupported)
                        Positioned(left:10,top:76,child:FloatingActionButton.small(heroTag:null,
                          tooltip:tr('موقع الانطلاق','Ma position','My location'),
                          onPressed:widget.canEdit&&!_locating?()=>_useGpsPickup():null,
                          child:const Icon(Icons.my_location))),
                      Positioned(
                        top: widget.immersive ? 76 : 10,
                        right: 10,
                        child: Material(
                          elevation: 2,
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          child: Column(
                            children: [
                              IconButton(
                                tooltip: '+',
                                onPressed: () => _zoom(1),
                                icon: const Icon(Icons.add),
                              ),
                              const SizedBox(width: 28, child: Divider(height: 1)),
                              IconButton(
                                tooltip: '−',
                                onPressed: () => _zoom(-1),
                                icon: const Icon(Icons.remove),
                              ),
                            ],
                          ),
                        ),
                      ),                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: DeligoMapAttribution(language:widget.language,bright:_mapBright,
                  diagnostic:_mapDiagnostic,
                  onRetry:()=>setState((){_mapTileRevision++;_mapDiagnostic=null;_showTileError=false;}),
                  onToggleStyle:()=>setState((){_mapBright=!_mapBright;_mapTileRevision++;_mapDiagnostic=null;_showTileError=false;})),
                      ),
                    ],
                  ),
                ),
              ),
            );
    final controls = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE0E8E3)),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if(widget.immersive) ...[
            Center(child:Container(width:44,height:5,decoration:BoxDecoration(color:const Color(0xFF98A2B3),borderRadius:BorderRadius.circular(8)))),
            const SizedBox(height:12),
          ],
          Text(widget.immersive ? tr('وين رايح؟','Où allez-vous ?','Where to?') : widget.title, style: const TextStyle(
            color: _ink, fontSize: 22, fontWeight: FontWeight.w800,
          )),
          const SizedBox(height: 10),
          if (!hasKey)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F5F3),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(tr('البحث وحساب المسار يحتاجان مفتاح Geoapify؛ الخريطة وGPS يعملان بدونه.',
                'La recherche et le calcul d’itinéraire nécessitent une clé Geoapify ; la carte et le GPS restent disponibles.',
                'Search and routing need a Geoapify key; the map and GPS remain available.')),
            ),
          ...[
            if(!widget.immersive) Text(widget.instructions, style: const TextStyle(
              color: Color(0xFF52645E), fontSize: 13,
            )),
            const SizedBox(height: 10),
            if (_gpsSupported && !widget.immersive) ...[
              Text(tr('نحدد نقطة الانطلاق تلقائيًا عند فتح التطبيق بعد إذن الموقع. يمكنك تغييرها.',
                'Le départ est localisé automatiquement avec votre autorisation. Modifiable.',
                'Pickup is located automatically with your permission. You can change it.'),
                style:const TextStyle(fontSize:12,color:_ink)),
              _gpsControl(),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  avatar: const Icon(Icons.my_location_rounded, size: 18),
                  label: Text(widget.pickupLabel),
                  selected: _target == RidePoint.pickup,
                  onSelected: (_) => setState(() => _target = RidePoint.pickup),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.location_on_outlined, size: 18),
                  label: Text(widget.destinationLabel),
                  selected: _target == RidePoint.destination,
                  onSelected: (_) => setState(() => _target = RidePoint.destination),
                ),
              ],
            ),
            const SizedBox(height: 10),
            PlaceSearch(
              compact: widget.immersive,
              afterFavorites:widget.services,
              apiKey: widget.apiKey,language:widget.language,enabled:widget.canEdit&&hasKey,
              target:_target.index,
              targetLabel:_target==RidePoint.pickup?widget.pickupLabel:widget.destinationLabel,
              owner:widget.favoriteOwner,bias:widget.pickup,activePoint:_point(_target),
              activeLabel:_labels[_target],onSelected:_choosePlace,
            ),
            _selectedLabel(RidePoint.pickup,widget.pickupLabel),
            _selectedLabel(RidePoint.destination,widget.destinationLabel),            const SizedBox(height:10),
            if(widget.immersive && _gpsSupported) ...[
              const SizedBox(height:12), _gpsControl(),
            ],
            if (!widget.immersive) map,
            if (_showTileError) ...[
              const SizedBox(height: 8),
              Text(deligoTileError(widget.language), style: const TextStyle(
                color: Color(0xFF9C382C), fontSize: 13,
              )),
            ],
            if (widget.pickup != null || widget.destination != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: !widget.canEdit ? null : () {
                    _locationGeneration++;
                    _manualPickup=true;
                    _autoAttempted=true;
                    widget.onClear();
                    setState(() {
                      _clearLabels();
                      _clearGpsCandidate();
                      _target = RidePoint.pickup;
                      _locationStatus = null;
                      _locationAccuracy = null;
                    });
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(widget.clearLabel),
                ),
              ),
          ],
        ],
      ),
    );
    if (!widget.immersive) return controls;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      map,
      controls,
    ]);
  }
}

// Attribution is shared in map_appearance.dart.
