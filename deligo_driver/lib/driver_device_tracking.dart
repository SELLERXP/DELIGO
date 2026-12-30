import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'driver_api.dart';
import 'deligo_gps.dart';
import 'tracking_map.dart';

class _LocationFailure implements Exception {
  const _LocationFailure(this.code);
  final String code;
}

/// Explicit foreground-only test device location. Not a verified GPS/fraud check.
/// No background location permission or automatic tracking is requested.
class DriverDeviceTracking extends StatefulWidget {
  const DriverDeviceTracking({
    super.key,
    required this.ride,
    required this.apiKey,
    required this.language,
  });
  final TestRide ride;
  final String apiKey;
  final int language;

  @override
  State<DriverDeviceTracking> createState() => _DriverDeviceTrackingState();
}

class _DriverDeviceTrackingState extends State<DriverDeviceTracking> with WidgetsBindingObserver {
  final _client = Supabase.instance.client;
  Timer? _timer;
  Future<void>? _pending;
  TrackingSample? _sample;
  DateTime? _lastPublishStarted;
  bool _mayRetryGps(String code) {
    final last = _lastPublishStarted;
    if (last == null || DateTime.now().difference(last).abs() >= const Duration(seconds: 20)) return false;
    return const {'stale_location','invalid_accuracy','position_timeout','position_unavailable'}.contains(code);
  }
  String _gpsFailureCode(String issue) => switch(issue) {
    'accuracy' => 'invalid_accuracy',
    'stale' => 'stale_location',
    'outside' => 'outside_test_area',
    'invalid_location' => 'invalid_coordinates',
    'timeout' => 'position_timeout',
    _ => 'position_unavailable',
  };
  String? _shareToken;
  String? _error;
  bool _foreground = true;
  bool _running = false;
  bool _started = false;
  bool _busy = false;
  bool _stopping = false;
  int _generation = 0;

  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  bool _activeLifecycle(AppLifecycleState? state) => state == null ||
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    _foreground = _activeLifecycle(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _activeLifecycle(state);
    // Inactive can be a permission prompt or an unfocused visible web window.
    // Hidden/paused/detached stops actual device tracking, never auto-resumes.
    if (!_foreground && mounted && _started && !_stopping) {
      unawaited(_stop());
    }
  }

  bool _live(int generation) => mounted && _foreground && _running &&
      !_stopping && generation == _generation;

  LatLng _point(String? value) {
    final parts = value?.split(',') ?? [];
    if (parts.length != 2) throw const FormatException('Missing ride endpoints');
    return trackingPoint(double.tryParse(parts[0].trim()), double.tryParse(parts[1].trim()));
  }

  Future<Position> _position(int generation,{bool initial = false}) async {
    try {
      if (!kIsWeb) {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw const _LocationFailure('service_disabled');
        }
        var permission = await Geolocator.checkPermission();
        if (initial && permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.deniedForever) {
          throw const _LocationFailure('permission_permanent');
        }
        if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
          throw const _LocationFailure('permission');
        }
      }
      // First fix precedes the short server share lease. Later reads remain
      // bounded to 12 seconds in total, just like the original tracking flow.
      return await deligoReadGps(
        isActive: () => _live(generation),
        primaryBudget: Duration(seconds: initial ? 8 : 4),
        fallbackBudget: Duration(seconds: initial ? 6 : 4),
        fallbackAccuracy: deligoTrackingAccuracy,
      );
    } on DeligoGpsFailure catch (failure) {
      throw _LocationFailure(_gpsFailureCode(failure.code));
    } on _LocationFailure {
      rethrow;
    } on LocationServiceDisabledException {
      throw const _LocationFailure('service_disabled');
    } on PermissionDeniedException {
      throw const _LocationFailure('permission');
    } on PermissionDefinitionsNotFoundException {
      throw const _LocationFailure('permission_manifest');
    } on TimeoutException {
      throw const _LocationFailure('position_timeout');
    } catch (_) {
      throw const _LocationFailure('position_unavailable');
    }
  }

  Future<void> _consent() async {
    if (_started || _busy || _stopping || !_foreground) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: widget.language == 0 ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(tr('مشاركة موقع الجهاز؟', 'Partager la position ?', 'Share device location?')),
          content: Text(tr(
            'سيُرسل موقع جهازك إلى صاحب هذه الرحلة التجريبية فقط، أثناء ظهور التطبيق. يمكنك الإيقاف في أي وقت. قد يكون الموقع تقريبيًا أو محاكى. استخدم المحاكاة إذا كنت لا ترغب في مشاركة موقعك الشخصي.',
            'La position de votre appareil sera partagée uniquement avec le passager de cette course test, tant que l’application est visible. Arrêt possible à tout moment. Position approximative ou simulée possible.',
            'Your device position will be shared only with the rider of this test trip while the app is visible. You can stop anytime. It may be approximate or emulated. Use simulation to avoid sharing personal location.',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('إلغاء', 'Annuler', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('أوافق وأشارك', 'Accepter et partager', 'Agree and share'))),
          ],
        ),
      ),
    );
    if (!mounted || accepted != true || !_foreground || _started || _busy) return;
    final generation = ++_generation;
    setState(() {
      _started = true; _running = true; _busy = true; _error = null; _sample = null; _lastPublishStarted = null;
    });
    _track(_begin(generation));
  }

  void _track(Future<void> task) {
    _pending = task;
    unawaited(task.whenComplete(() {
      if (identical(_pending, task)) _pending = null;
    }));
  }

  // Only fixed diagnostic codes are shown; never expose location or tokens.
  Future<Object?> _rpc(String function, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(function, params: params).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw const _LocationFailure('server_timeout');
    } catch (_) {
      throw const _LocationFailure('server_connection');
    }
  }

  _LocationFailure _serverFailure(Object? value) {
    final result = value is Map ? value['result'] : null;
    return _LocationFailure(switch (result) {
      'invalid_location' => 'invalid_location',
      'not_approved' => 'server_not_approved',
      'unavailable' => 'server_unavailable',
      'share_expired' => 'server_expired',
      'too_fast' => 'server_rate',
      _ => 'server',
    });
  }

  Future<void> _begin(int generation) async {
    try {
      var position = await _position(generation,initial: true);
      if (!_live(generation)) return;
      final value = await _rpc('deligo_driver_start_device_share',
        {'p_ride_id': widget.ride.id});
      if (value is! Map || value['result'] != 'started' || value['share_token'] is! String) {
        throw _serverFailure(value);
      }
      final token = value['share_token'] as String;
      _shareToken = token;
      if (!_live(generation)) {
        await _revokeQuietly(token);
        if (_shareToken == token) _shareToken = null;
        return;
      }
      if (deligoPositionIssue(position, now: DateTime.now(), maxAccuracy: deligoTrackingAccuracy) != null) {
        position = await _position(generation);
      }
      await _publish(position, token, generation);
      if (_live(generation)) {
        _timer = Timer.periodic(const Duration(seconds: 8), (_) {
          if (_live(generation) && !_busy) {
            setState(() => _busy = true);
            _track(_next(generation));
          }
        });
      }
    } catch (error) {
      await _fail(generation, error is _LocationFailure ? error.code : 'unexpected');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next(int generation) async {
    try {
      final token = _shareToken;
      if (token == null) throw const _LocationFailure('server');
      final position = await _position(generation);
      if (!_live(generation)) return;
      await _publish(position, token, generation);
    } catch (error) {
      final code=error is _LocationFailure ? error.code : 'unexpected';
      if (_live(generation) && _mayRetryGps(code)) {
        // Do not upload a cached or inaccurate position. Try again during
        // the existing short lease, without extending it artificially.
        setState(() { _sample=null; _error='gps_retry'; });
      } else {
        await _fail(generation,code);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish(Position position, String token, int generation) async {
    if (!_live(generation)) return;
    final issue=deligoPositionIssue(position,now:DateTime.now(),maxAccuracy:deligoTrackingAccuracy);
    if(issue!=null)throw _LocationFailure(_gpsFailureCode(issue));
    final requestStarted=DateTime.now();
    final value = await _rpc('deligo_driver_publish_device_location', {
      'p_ride_id': widget.ride.id, 'p_share_token': token,
      'p_latitude': position.latitude, 'p_longitude': position.longitude,
      'p_accuracy_m': position.accuracy,
    });
    if (value is! Map || value['result'] != 'published') {
      throw _serverFailure(value);
    }
    final TrackingSample sample;
    try {
      sample = TrackingSample.fromJson(value['location']);
    } catch (_) {
      throw const _LocationFailure('server');
    }
    if (sample.source != TrackingSource.device) throw const _LocationFailure('server');
    if (_live(generation)) setState(() {
      _sample=sample; _error=null; _lastPublishStarted=requestStarted;
    });
  }

  Future<void> _revoke(String token) async {
    final value = await _rpc('deligo_driver_stop_device_share', {
      'p_ride_id': widget.ride.id, 'p_share_token': token,
    });
    if (value != 'stopped') throw const _LocationFailure('server');
  }

  Future<void> _revokeQuietly(String token) async {
    try { await _revoke(token); } catch (_) { /* short lease expires */ }
  }

  Future<void> _fail(int generation, String code) async {
    if (!_live(generation)) return;
    _timer?.cancel();
    _generation++;
    final token = _shareToken;
    _shareToken = null;
    setState(() {
      _running = false; _started = false; _sample = null; _error = code;
    });
    if (token != null) await _revokeQuietly(token);
  }

  Future<void> _stop() async {
    if (!mounted || _stopping || !_started) return;
    _timer?.cancel();
    _generation++;
    setState(() {
      _running = false; _stopping = true; _sample = null; _error = null;
    });
    final token = _shareToken;
    final pending = _pending;
    _shareToken = null;
    bool confirmed = true;
    try {
      // Revoke immediately, before waiting for a delayed acquisition/upload.
      if (token != null) await _revoke(token);
    } catch (_) {
      confirmed = false;
    }
    if (pending != null) {
      try { await pending; } catch (_) { confirmed = false; }
    }
    if (mounted) setState(() {
      _started = false; _stopping = false; _busy = false;
      if (!confirmed) _error = 'stop_unconfirmed';
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _running = false;
    _generation++;
    final token = _shareToken;
    _shareToken = null;
    if (token != null) unawaited(_revokeQuietly(token));
    // If start is still in flight, _begin checks its generation/mounted and
    // revokes the eventual token; it never publishes after disposal.
    super.dispose();
  }

  String _errorText(String code) => switch (code) {
    'invalid_coordinates' => tr(
      '[GPS-01] لم يرجع الجهاز إحداثيات صالحة.',
      '[GPS-01] Coordonnées non valides renvoyées par l’appareil.',
      '[GPS-01] The device returned invalid coordinates.',
    ),
    'outside_test_area' => tr(
      '[GPS-02] الموقع الذي قرأه الجهاز خارج نطاق اختبار الجزائر. إذا كنت تستخدم Chrome فتحقق من المحاكاة، وإلا تحقق من موقع الهاتف.',
      '[GPS-02] Position hors zone de test algérienne. Vérifiez la simulation Chrome ou la position du téléphone.',
      '[GPS-02] Location outside the Algeria test area. Check Chrome simulation or the phone location.',
    ),
    'invalid_accuracy' => tr(
      '[GPS-03] قراءة الموقع غير صالحة أو تجاوزت حد المشاركة التجريبية (10 كم).',
      '[GPS-03] Précision GPS invalide ou supérieure à la limite de partage test (10 km).',
      '[GPS-03] Invalid GPS accuracy or above the test sharing limit (10 km).',
    ),
    'stale_location' => tr(
      '[GPS-04] لا توجد قراءة GPS حديثة خلال 30 ثانية. تحقق من ضبط ساعة الهاتف تلقائيًا.',
      '[GPS-04] Aucune lecture GPS récente sous 30 s. Vérifiez l’heure automatique.',
      '[GPS-04] No fresh GPS reading within 30 seconds. Check automatic device time.',
    ),
    'gps_retry' => tr(
      'ننتظر قراءة GPS حديثة ودقيقة؛ لا نرسل موقعًا قديمًا. سنعيد المحاولة.',
      'En attente d’une position GPS récente et précise. Nouvelle tentative.',
      'Waiting for a fresh, accurate GPS fix. Retrying without sending a stale position.',
    ),
    'invalid_location' => tr(
      '[GPS-05] قرأ التطبيق الموقع لكن الخادم رفض بياناته. تحقق من إعدادات الخادم.',
      '[GPS-05] Position obtenue, mais refusée par le serveur.',
      '[GPS-05] Location obtained but rejected by the server.',
    ),
    'service_disabled' => tr(
      '[GPS-06] خدمة الموقع مغلقة. فعّل الموقع في إعدادات الهاتف.',
      '[GPS-06] Service de localisation désactivé. Activez-le dans les paramètres.',
      '[GPS-06] Location services disabled. Enable location in settings.',
    ),
    'permission' => tr(
      '[GPS-07] لم يتم منح إذن الموقع. اسمح بالموقع أثناء استخدام التطبيق.',
      '[GPS-07] Autorisation refusée. Autorisez la localisation pendant l’utilisation.',
      '[GPS-07] Location permission denied. Allow location while using the app.',
    ),
    'permission_permanent' => tr(
      '[GPS-08] إذن الموقع مرفوض في الإعدادات. افتح معلومات التطبيق ثم الأذونات واختر الموقع الدقيق.',
      '[GPS-08] Autorisation bloquée. Ouvrez les paramètres de l’application et autorisez la position précise.',
      '[GPS-08] Permission blocked. Open app settings and grant precise location.',
    ),
    'position_timeout' => tr(
      '[GPS-09] انتهت مهلة الحصول على الموقع. جرّب في مكان مفتوح، وأبقِ التطبيق ظاهرًا.',
      '[GPS-09] Délai de localisation dépassé. Réessayez à ciel ouvert, application visible.',
      '[GPS-09] Location timed out. Retry outdoors and keep the app visible.',
    ),
    'position_unavailable' => tr(
      '[GPS-10] تعذر قراءة موقع الجهاز من نظام التشغيل. تحقق من إعدادات الموقع ثم حاول مجددًا.',
      '[GPS-10] Position indisponible auprès du système. Vérifiez les paramètres et réessayez.',
      '[GPS-10] The operating system could not supply a position. Check settings and retry.',
    ),
    'server_timeout' => tr(
      '[GPS-11] حصل التطبيق على قراءة الموقع لكن مهلة اتصال خادم المشاركة انتهت.',
      '[GPS-11] Position obtenue, délai de connexion au serveur dépassé.',
      '[GPS-11] Position read, but the sharing server timed out.',
    ),
    'server_connection' => tr(
      '[GPS-12] حصل التطبيق على قراءة الموقع لكن اتصال المشاركة بالخادم لم ينجح. تحقق من الاتصال ثم أعد المحاولة.',
      '[GPS-12] Position obtenue, mais requête de partage échouée. Réessayez.',
      '[GPS-12] Position read, but the sharing server request failed. Retry.',
    ),
    'permission_manifest' => tr(
      '[GPS-13] إعداد إذن الموقع مفقود في نسخة التطبيق. يلزم تصحيح ملف AndroidManifest وإعادة البناء.',
      '[GPS-13] Autorisation manquante dans le manifeste Android. Reconstruction nécessaire.',
      '[GPS-13] Location permission missing from the Android manifest. Rebuild required.',
    ),
    'server_not_approved' => tr(
      '[GPS-14] الخادم لم يعتمد حساب السائق للمشاركة التجريبية.',
      '[GPS-14] Chauffeur non autorisé au partage test.',
      '[GPS-14] Driver not approved for test sharing.',
    ),
    'server_unavailable' => tr(
      '[GPS-15] لم تعد الرحلة مؤهلة لمشاركة الموقع. حدّث الطلب الحالي.',
      '[GPS-15] Course non disponible pour le partage. Actualisez la course.',
      '[GPS-15] Ride no longer eligible for sharing. Refresh the current ride.',
    ),
    'server_expired' => tr(
      '[GPS-16] انتهت جلسة المشاركة. أعد تشغيل المشاركة.',
      '[GPS-16] Session de partage expirée. Relancez le partage.',
      '[GPS-16] Sharing session expired. Restart sharing.',
    ),
    'server_rate' => tr(
      '[GPS-17] رفض الخادم تحديثًا سريعًا. انتظر قليلًا ثم أعد المشاركة.',
      '[GPS-17] Mise à jour trop rapide. Attendez puis réessayez.',
      '[GPS-17] Update too frequent. Wait briefly and retry sharing.',
    ),
    'stop_unconfirmed' => tr(
      'توقفت الإرسالات محليًا. لم يؤكد الخادم الإيقاف، وسينتهي إذن المشاركة تلقائيًا.',
      'Envoi local arrêté. Arrêt serveur non confirmé ; la session expirera.',
      'Local uploads stopped. Server stop unconfirmed; the sharing lease expires automatically.',
    ),
    'server' => tr(
      '[GPS-18] لم يؤكد الخادم المشاركة. تحقق من الاتصال ومن SQL والرحلة النشطة، ثم حاول مجددًا.',
      '[GPS-18] Partage non confirmé. Vérifiez la connexion, SQL et la course active.',
      '[GPS-18] Sharing not confirmed. Check connection, SQL and the active ride.',
    ),
    _ => tr(
      '[GPS-19] حدث خطأ غير متوقع في مشاركة الموقع.',
      '[GPS-19] Erreur inattendue de partage.',
      '[GPS-19] Unexpected location sharing error.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final LatLng pickup;
    final LatLng destination;
    try {
      pickup = _point(widget.ride.pickup);
      destination = _point(widget.ride.destination);
    } catch (_) {
      return Text(tr('تعذر قراءة نقطتي الرحلة.', 'Points indisponibles.', 'Ride points unavailable.'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr('مشاركة موقع الجهاز', 'Partage de position', 'Device location sharing'),
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
      const SizedBox(height: 7),
      Text(tr('اختياري أثناء الرحلة التجريبية. يشارك التطبيق موقع الجهاز الذي يوفره النظام أثناء ظهور التطبيق فقط؛ لا نتحقق من أنه GPS حقيقي.',
        'Facultatif pendant la course test, uniquement lorsque l’application est visible. Position non vérifiée.',
        'Optional during a test ride, while the app is visible only. Device location is not verified GPS.')),
      const SizedBox(height: 12),
      TrackingMap(apiKey: widget.apiKey, pickup: pickup, destination: destination,
        sample: _sample, language: widget.language, deviceMode: true),
      if (_sample != null) ...[
        const SizedBox(height: 10),
        Text(_sample!.accuracyMeters!>deligoPreciseAccuracy
          ?tr('المشاركة مفعّلة بموقع تقريبي — ${_sample!.accuracyMeters!.round()} م',
            'Partage actif : position approximative ~${_sample!.accuracyMeters!.round()} m',
            'Sharing active: approximate location ~${_sample!.accuracyMeters!.round()} m')
          :tr('المشاركة مفعّلة — دقة تقريبية ${_sample!.accuracyMeters!.round()} م',
            'Partage actif — précision ~${_sample!.accuracyMeters!.round()} m',
            'Sharing active — accuracy ~${_sample!.accuracyMeters!.round()} m'),
          style: const TextStyle(color: Color(0xFF075F54), fontWeight: FontWeight.w800)),
      ],
      if (_busy && _sample == null && _started && !_stopping) ...[
        const SizedBox(height: 10),
        const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Text(tr('جارٍ الحصول على الموقع وبدء المشاركة. قد تستغرق القراءة الأولى دقيقة على Android. أبقِ التطبيق ظاهرًا.',
          'Localisation et démarrage du partage. La première position peut prendre une minute sur Android. Gardez l’application visible.',
          'Getting location and starting sharing. The first Android fix may take a minute. Keep the app visible.')),
      ],
      if (_error != null) Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Text(_errorText(_error!), style: const TextStyle(color: Color(0xFF9C382C))),
      ),
      if (!kIsWeb && (_error == 'permission' || _error == 'permission_permanent' || _error == 'service_disabled'))
        TextButton.icon(onPressed: () async {
          try {
            if (_error == 'service_disabled') { await Geolocator.openLocationSettings(); }
            else { await Geolocator.openAppSettings(); }
          } catch (_) {}
        }, icon: const Icon(Icons.settings_outlined),
          label: Text(tr('إعدادات الموقع','Réglages de localisation','Location settings'))),
      const SizedBox(height: 12),
      if (!_started)
        FilledButton.icon(
          key: const ValueKey('start-device-sharing'),
          onPressed: _busy || _stopping || !_foreground ? null : _consent,
          icon: const Icon(Icons.my_location_rounded),
          label: Text(tr('مشاركة موقع الجهاز', 'Partager ma position', 'Share device location')),
        )
      else
        OutlinedButton.icon(
          key: const ValueKey('stop-device-sharing'),
          onPressed: _stopping ? null : _stop,
          icon: const Icon(Icons.stop_circle_outlined),
          label: Text(_stopping
            ? tr('جارٍ الإيقاف…', 'Arrêt…', 'Stopping…')
            : tr('إيقاف مشاركة الموقع', 'Arrêter le partage', 'Stop location sharing')),
        ),
    ]);
  }
}
