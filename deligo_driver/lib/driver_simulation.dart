import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'driver_api.dart';
import 'tracking_map.dart';

const _green = Color(0xFF075F54);

class DriverSimulation extends StatefulWidget {
  const DriverSimulation({
    super.key,
    required this.ride,
    required this.apiKey,
    required this.language,
  });

  final TestRide ride;
  final String apiKey;
  final int language;

  @override
  State<DriverSimulation> createState() => _DriverSimulationState();
}

class _DriverSimulationState extends State<DriverSimulation> {
  final _client = Supabase.instance.client;
  Timer? _timer;
  Future<void>? _pending;
  TrackingSample? _sample;
  bool _running = false;
  bool _stopping = false;
  bool _publishing = false;
  bool _failed = false;
  bool _started = false;

  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  // The assigned endpoints are from a validated test ride, not device GPS.
  LatLng _point(String? value) {
    final parts = value?.split(',') ?? [];
    if (parts.length != 2) throw const FormatException('Missing test ride point');
    return trackingPoint(double.tryParse(parts[0].trim()), double.tryParse(parts[1].trim()));
  }

  void _send(int progress) {
    if (!_running || _publishing || _stopping || !mounted) return;
    setState(() => _publishing = true);
    final pending = _publish(progress);
    _pending = pending;
    unawaited(pending.whenComplete(() {
      if (identical(_pending, pending)) _pending = null;
    }));
  }

  Future<void> _publish(int progress) async {
    try {
      final value = await _client.rpc('deligo_driver_simulate_location', params: {
        'p_ride_id': widget.ride.id, 'p_progress': progress,
      }).timeout(const Duration(seconds: 12));

      if (value is! Map || value['result'] != 'published') {
        throw const FormatException('Simulation not confirmed');
      }
      final sample = TrackingSample.fromJson(value['location']);
      if (sample.source != TrackingSource.simulation) throw const FormatException('Wrong tracking source');
      if (!mounted) return;
      setState(() {
        _sample = sample;
        _failed = false;
        if (sample.progress! >= 100) _running = false;
      });
      if (sample.progress! >= 100) _timer?.cancel();
    } catch (_) {
      _timer?.cancel();
      if (mounted) setState(() { _running = false; _failed = true; });
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  void _start() {
    if (_running || _stopping || _publishing || _started || !mounted) return;
    setState(() { _running = true; _started = true; _failed = false; });
    _send(0);
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!_running || _publishing || !mounted) return;
      final progress = ((_sample?.progress ?? 0) + 10).clamp(0, 100).toInt();
      _send(progress);
    });
  }

  Future<void> _stopRemote(String rideId) async {
    final result = await _client.rpc('deligo_driver_stop_simulation',
      params: {'p_ride_id': rideId}).timeout(const Duration(seconds: 12));
    if (result != 'stopped') throw const FormatException('Stop not confirmed');
  }

  Future<void> _stop() async {
    if (_stopping || !mounted) return;
    setState(() { _stopping = true; _running = false; _failed = false; });
    _timer?.cancel();
    final pending = _pending;
    try {
      if (pending != null) await pending;
      await _stopRemote(widget.ride.id);
      if (mounted) setState(() { _sample = null; _started = false; });
    } catch (_) {
      if (mounted) setState(() { _sample = null; _failed = true; });
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _running = false;
    // Best effort only: if app/network closes, the rider cannot see a sample
    // older than 45 seconds; lifecycle completion/release also removes it.
    if (_started) {
      final pending = _pending;
      final rideId = widget.ride.id;
      unawaited(_cleanup(pending, rideId));
    }
    super.dispose();
  }

  Future<void> _cleanup(Future<void>? pending, String rideId) async {
    try {
      if (pending != null) await pending;
      await _stopRemote(rideId);
    } catch (_) {
      // No personal GPS data; the server filters stale samples.
    }
  }

  @override
  Widget build(BuildContext context) {
    final LatLng pickup;
    final LatLng destination;
    try {
      pickup = _point(widget.ride.pickup);
      destination = _point(widget.ride.destination);
    } catch (_) {
      return Text(tr('تعذر قراءة نقطتي الرحلة.', 'Points de course indisponibles.', 'Ride points unavailable.'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('خريطة محاكاة السائق', 'Carte de simulation', 'Driver simulation map'),
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 7),
      Text(tr('الموقع اصطناعي ويتحرك في خط مستقيم بين النقطتين. لا يمثل طريقًا حقيقيًا ولا يستخدم GPS.',
        'Position simulée en ligne droite entre les points. Ni itinéraire réel ni GPS.',
        'Straight-line simulated position. Neither a road route nor device GPS.'),
        style: const TextStyle(fontSize: 13, color: Color(0xFF52645E))),
      const SizedBox(height: 12),
      TrackingMap(apiKey: widget.apiKey, pickup: pickup, destination: destination,
        sample: _sample, language: widget.language),
      const SizedBox(height: 12),
      if (_sample != null) ...[
        LinearProgressIndicator(value: _sample!.progress! / 100),
        const SizedBox(height: 8),
        Text(tr('آخر نقطة مرسلة: ${_sample!.progress}%', 'Dernier point envoyé : ${_sample!.progress}%', 'Last point sent: ${_sample!.progress}%'),
          style: const TextStyle(fontWeight: FontWeight.w700, color: _green)),
      ],
      if (_failed) Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(tr('لم يتم تأكيد المشاركة أو الإيقاف. أوقف المحاكاة وحاول مجددًا. تختفي النقطة القديمة بعد 45 ثانية.',
          'Partage ou arrêt non confirmé. Arrêtez et réessayez. Le point expire après 45 secondes.',
          'Share or stop not confirmed. Stop and retry. Old sample expires after 45 seconds.'),
          style: const TextStyle(color: Color(0xFF9C382C))),
      ),
      const SizedBox(height: 10),
      if (!_started)
        FilledButton.icon(
          key: const ValueKey('start-test-simulation'),
          onPressed: _startingBlocked ? null : _start,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(tr('بدء محاكاة حركة السيارة', 'Démarrer la simulation', 'Start car simulation')),
        )
      else
        OutlinedButton.icon(
          onPressed: _stopping ? null : _stop,
          icon: const Icon(Icons.stop_circle_outlined),
          label: Text(_stopping
            ? tr('جارٍ الإيقاف…', 'Arrêt en cours…', 'Stopping…')
            : tr('إيقاف ومحو موقع المحاكاة', 'Arrêter et effacer la position', 'Stop and clear simulation')),
        ),
    ]);
  }

  bool get _startingBlocked => _publishing || _stopping || _running;
}
