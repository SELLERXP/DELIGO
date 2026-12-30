import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'map_appearance.dart';
import 'routing_service.dart';

const _green = Color(0xFF075F54);
const _red = Color(0xFFC14B3F);
const _blue = Color(0xFF186DAD);

LatLng trackingPoint(Object? lat, Object? lon) {
  if (lat is! num || lon is! num || !lat.isFinite || !lon.isFinite ||
      lat.abs() > 90 || lon.abs() > 180) {
    throw const FormatException('Invalid tracking point');
  }
  return LatLng(lat.toDouble(), lon.toDouble());
}

enum TrackingSource { simulation, device }

class TrackingSample {
  const TrackingSample({
    required this.point, required this.source, required this.updatedAt,
    this.progress, this.accuracyMeters,
  });
  final LatLng point;
  final TrackingSource source;
  final int? progress;
  final double? accuracyMeters;
  final DateTime updatedAt;

  factory TrackingSample.fromJson(Object? value) {
    if (value is! Map || value['updated_at'] is! String) {
      throw const FormatException('Invalid tracking sample');
    }
    final source = switch (value['source']) {
      'simulation' => TrackingSource.simulation,
      'device' => TrackingSource.device,
      _ => throw const FormatException('Unknown tracking source'),
    };
    int? progress;
    double? accuracy;
    if (source == TrackingSource.simulation) {
      final n = value['progress_percent'];
      if (n is! num || !n.isFinite || n < 0 || n > 100 || n % 1 != 0) {
        throw const FormatException('Invalid simulation progress');
      }
      progress = n.toInt();
    } else {
      final n = value['accuracy_m'];
      if (n is! num || !n.isFinite || n < 0 || n > 10000) {
        throw const FormatException('Invalid device accuracy');
      }
      accuracy = n.toDouble();
    }
    return TrackingSample(
      point: trackingPoint(value['latitude'], value['longitude']),
      source: source, progress: progress, accuracyMeters: accuracy,
      updatedAt: DateTime.parse(value['updated_at'] as String),
    );
  }
}

/// Same OpenStreetMap-based Geoapify tiles as the rider booking map.
/// Road preview comes from the routing service, not simulated movement.
class TrackingMap extends StatefulWidget {
  const TrackingMap({
    super.key,
    required this.apiKey,
    required this.pickup,
    required this.destination,
    required this.sample,
    required this.language,
    this.deviceMode = false,
  });
  final String apiKey;
  final LatLng pickup;
  final LatLng destination;
  final TrackingSample? sample;
  final int language;
  final bool deviceMode;

  @override
  State<TrackingMap> createState() => _TrackingMapState();
}

class _TrackingMapState extends State<TrackingMap> {
  final _controller = MapController();
  RideRoute? _roadRoute;
  int _routeGeneration=0;
  bool _routeFailed=false;
  bool _routeLoading=false;

  @override void initState(){
    super.initState();
    _loadRoadRoute();
  }
  Future<void> _loadRoadRoute() async {
    final generation=++_routeGeneration;
    if(widget.apiKey.trim().isEmpty)return;
    setState((){_roadRoute=null;_routeFailed=false;_routeLoading=true;});
    try{
      final route=await GeoapifyRoutingService(apiKey:widget.apiKey).calculate(widget.pickup,widget.destination);
      if(!mounted||generation!=_routeGeneration)return;
      setState(()=>_roadRoute=route);
      WidgetsBinding.instance.addPostFrameCallback((_)=>_fit());
    }catch(_){if(mounted&&generation==_routeGeneration)setState(()=>_routeFailed=true);}
    finally{if(mounted&&generation==_routeGeneration)setState(()=>_routeLoading=false);}
  }
  bool _ready = false;  bool _tileError = false;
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
  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  void _fit() {
    if (!_ready || !mounted) return;
    _controller.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints([
        widget.pickup, widget.destination,
        for(final segment in _roadRoute?.segments??const <List<LatLng>>[])...segment,
        if (widget.sample?.source == TrackingSource.device) widget.sample!.point,
      ]),
      padding: const EdgeInsets.all(42),
      maxZoom: 16,
    ));
  }

  @override
  void didUpdateWidget(covariant TrackingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(widget.pickup!=oldWidget.pickup||widget.destination!=oldWidget.destination||widget.apiKey!=oldWidget.apiKey){
      _loadRoadRoute();
    }
    if (widget.pickup != oldWidget.pickup || widget.destination != oldWidget.destination ||
        (widget.sample?.source == TrackingSource.device &&
          oldWidget.sample?.source != TrackingSource.device)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    }
  }

  void _onTileError() {
    if (_tileError || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_tileError) setState(() => _tileError = true);
    });
  }

  @override
  void dispose() {
    _routeGeneration++;
    _controller.dispose();
    super.dispose();
  }

  Marker _marker(LatLng point, IconData icon, Color color, String label) => Marker(
    point: point, width: 42, height: 42,
    child: Semantics(
      label: label,
      child: Container(
        decoration: BoxDecoration(
          color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
        ),
        child: icon==Icons.directions_car_rounded?Padding(padding:const EdgeInsets.all(1),
          child:Image.asset('assets/deligo_launch/ride.png',fit:BoxFit.contain,excludeFromSemantics:true,
            errorBuilder:(_,error,stack)=>Icon(icon,color:Colors.white,size:23))):Icon(icon, color: Colors.white, size: 23),
      ),
    ),
  );

  Widget _legend(IconData icon, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [Icon(icon, color: color, size: 18), const SizedBox(width: 5), Text(label)],
  );

  // Attribution is shared in map_appearance.dart.

  @override
  Widget build(BuildContext context) {
    final key = widget.apiKey.trim();
    final sample = widget.sample;
    if (key.isEmpty) {
      return Text(tr('أعد التشغيل بمفتاح Geoapify الخاص بالعميل لعرض الخريطة.',
        'Relancez avec la clé Geoapify client pour afficher la carte.',
        'Restart with the client Geoapify key to show the map.'));
    }    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 300,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(children: [
              Positioned.fill(child: FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter: widget.pickup,
                  initialZoom: 12,
                  minZoom: 4,
                  maxZoom: 18,
                  onMapReady: () {
                    _ready = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
                  },
                ),
                children: [                  deligoTileLayer(geoapifyKey:key,bright:_mapBright,revision:_mapTileRevision,onDiagnostic:_reportDeligoTileDiagnostic,
                    packageName:'com.deligo.deligo_driver',onError:_onTileError),
                  if(_roadRoute!=null)PolylineLayer(polylines:[
                    for(final segment in _roadRoute!.segments)Polyline(points:segment,strokeWidth:6,
                      color:const Color(0xFF00E3AC),borderStrokeWidth:2,borderColor:const Color(0xFF12384A)),
                  ]),
                  MarkerLayer(markers: [
                    _marker(widget.pickup, Icons.my_location_rounded, _green, tr('الانطلاق', 'Départ', 'Pickup')),
                    _marker(widget.destination, Icons.location_on_rounded, _red, tr('الوجهة', 'Destination', 'Destination')),
                    if (sample != null)
                      _marker(sample.point, Icons.directions_car_rounded, _blue, sample.source == TrackingSource.device
                        ? tr('موقع جهاز السائق', 'Position de l’appareil', 'Driver device position')
                        : tr('موقع السيارة الاصطناعي', 'Position simulée', 'Simulated car')),
                  ]),
                ],
              )),
              Positioned(top: 8, right: 8, child: Material(
                color: Colors.white, borderRadius: BorderRadius.circular(8), elevation: 2,
                child: IconButton(onPressed: _fit, icon: const Icon(Icons.fit_screen_rounded),
                  tooltip: tr('عرض الرحلة', 'Voir la course', 'Fit ride')),
              )),
              Positioned(bottom: 0, left: 0, right: 0, child: DeligoMapAttribution(language:widget.language,bright:_mapBright,
                  diagnostic:_mapDiagnostic,
                  onRetry:()=>setState((){_mapTileRevision++;_mapDiagnostic=null;_tileError=false;}),
                  onToggleStyle:()=>setState((){_mapBright=!_mapBright;_mapTileRevision++;_mapDiagnostic=null;_tileError=false;}))),
            ]),
          ),
        ),
      ),
      if(_routeLoading)Text(tr('تحميل المسار…','Chargement de l’itinéraire…','Loading road route…')),
      if(_routeFailed)TextButton.icon(onPressed:_loadRoadRoute,icon:const Icon(Icons.refresh),
        label:Text(tr('المسار غير متاح، أعد المحاولة','Itinéraire indisponible, réessayer','Route unavailable, retry'))),
      const SizedBox(height: 10),
      Wrap(spacing: 12, runSpacing: 6, children: [
        _legend(Icons.my_location_rounded, _green, tr('الانطلاق', 'Départ', 'Pickup')),
        _legend(Icons.location_on_rounded, _red, tr('الوجهة', 'Destination', 'Destination')),
        _legend(Icons.directions_car_rounded, _blue, (widget.deviceMode || sample?.source == TrackingSource.device)
            ? tr('جهاز السائق', 'Appareil chauffeur', 'Driver device')
            : tr('سيارة محاكاة', 'Voiture simulée', 'Simulated car')),
      ]),
      if (_tileError) Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(deligoTileError(widget.language),
          style: const TextStyle(color: _red)),
      ),
    ]);
  }
}
