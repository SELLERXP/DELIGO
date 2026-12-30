import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'tracking_map.dart';
import 'deligo_gps.dart';
import 'arrival_estimate.dart';

class RiderTrackingSnapshot {
  const RiderTrackingSnapshot({
    required this.available, this.pickup, this.destination, this.sample,
  });

  final bool available;
  final LatLng? pickup;
  final LatLng? destination;
  final TrackingSample? sample;

  factory RiderTrackingSnapshot.fromJson(Object? value) {
    if (value is! Map || value['available'] is! bool) {
      throw const FormatException('Invalid tracking response');
    }
    if (value['available'] == false) {
      return const RiderTrackingSnapshot(available: false);
    }
    return RiderTrackingSnapshot(
      available: true,
      pickup: trackingPoint(value['pickup_lat'], value['pickup_lon']),
      destination: trackingPoint(value['destination_lat'], value['destination_lon']),
      sample: value['location'] == null ? null : TrackingSample.fromJson(value['location']),
    );
  }
}

class RiderTrackingPanel extends StatefulWidget {
  const RiderTrackingPanel({
    super.key,
    required this.rideId,
    required this.apiKey,
    required this.language,
    this.approaching=false,
  });
  final String rideId;
  final bool approaching;
  final String apiKey;
  final int language;

  @override
  State<RiderTrackingPanel> createState() => _RiderTrackingPanelState();
}

class _RiderTrackingPanelState extends State<RiderTrackingPanel> with WidgetsBindingObserver {
  late final Timer _timer;
  RiderTrackingSnapshot? _snapshot;
  bool _loading = false;
  bool _failed = false;
  bool _foreground = true;

  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_foreground && !_loading && mounted) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (!mounted) return;
    if (!_foreground) {
      setState(() => _snapshot = null);
    } else {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted || _loading) return;
    setState(() { _loading = true; _failed = false; });
    try {
      final value = await Supabase.instance.client.rpc('deligo_rider_test_tracking',
        params: {'p_ride_id': widget.rideId}).timeout(const Duration(seconds: 12));
      final snapshot = RiderTrackingSnapshot.fromJson(value);
      if (mounted && _foreground) setState(() => _snapshot = snapshot);
    } catch (_) {
      // Do not keep an old simulated marker on a failed tracking request.
      if (mounted) setState(() { _failed = true; _snapshot = null; });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final received = snapshot?.sample;
    final rejected = received != null && received.source == TrackingSource.device &&
      deligoGpsIssue(latitude:received.point.latitude,longitude:received.point.longitude,
        accuracy:received.accuracyMeters ?? double.nan,
        timestamp:received.updatedAt,now:DateTime.now(),maxAccuracy:deligoTrackingAccuracy) != null;
    final sample = rejected ? null : received;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(tr('خريطة تتبع السائق', 'Suivi du chauffeur', 'Driver tracking'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        IconButton(
          onPressed: _loading ? null : () => _refresh(),
          icon: const Icon(Icons.refresh_rounded),
          tooltip: tr('تحديث الموقع', 'Actualiser la position', 'Refresh position'),
        ),
      ]),
      if (_failed)
        Text(tr('تعذر التحقق من الموقع. أعد التحديث.', 'Position indisponible. Réessayez.', 'Could not verify position. Retry.'),
          style: const TextStyle(color: Color(0xFF9C382C)))
      else if (snapshot == null)
        const LinearProgressIndicator()
      else if (!snapshot.available)
        Text(tr('التتبع غير متاح لهذه الرحلة.', 'Suivi indisponible pour cette course.', 'Tracking unavailable for this ride.'))
      else ...[
        TrackingMap(apiKey: widget.apiKey, pickup: snapshot.pickup!,
          destination: snapshot.destination!, sample: sample, language: widget.language),
        if(widget.approaching&&sample!=null&&sample.source==TrackingSource.device&&
            (sample.accuracyMeters??double.infinity)<=deligoPreciseAccuracy)
          ArrivalEstimate(sample:sample,pickup:snapshot.pickup!,apiKey:widget.apiKey,language:widget.language),
        const SizedBox(height: 9),
        Text(sample == null
          ? (rejected
              ? tr('ننتظر موقعًا حديثًا ودقيقًا للسائق. آخر قراءة غير كافية للتتبع.',
                'En attente d’une position récente et précise du chauffeur.',
                'Waiting for a fresh, accurate driver location.')
              : tr('في انتظار مشاركة موقع السائق.', 'En attente du partage de position.', 'Waiting for driver location sharing.'))
          : sample.source == TrackingSource.device
            ? (sample.accuracyMeters!>deligoPreciseAccuracy
              ?tr('موقع السائق تقريبي — هامش الدقة ${sample.accuracyMeters!.round()} م',
                'Position approximative du chauffeur — ~${sample.accuracyMeters!.round()} m',
                'Approximate driver location — ~${sample.accuracyMeters!.round()} m')
              :tr('موقع الجهاز — دقة تقريبية ${sample.accuracyMeters!.round()} م',
                'Position appareil — précision ~${sample.accuracyMeters!.round()} m',
                'Device position — accuracy ~${sample.accuracyMeters!.round()} m'))
            : tr('موقع اصطناعي — التقدم ${sample.progress}%', 'Position simulée — progression ${sample.progress}%', 'Simulated position — ${sample.progress}% progress'),
          style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF075F54))),
        const SizedBox(height: 5),
        Text(tr('تحديث كل 5 ثوانٍ أثناء فتح الخريطة. موقع الجهاز قد يكون تقريبيًا أو محاكى.',
          'Actualisation toutes les 5 secondes. La position appareil peut être approximative ou simulée.',
          'Updates every 5 seconds while map is open. Device location may be approximate or emulated.'),
          style: const TextStyle(fontSize: 12, color: Color(0xFF52645E))),
      ],
    ]);
  }
}
