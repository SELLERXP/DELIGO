import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Existing test envelope; this is not a legal/geographic border polygon.
/// 100m is a quality label, not a blocker for displaying a valid location.
/// Nearby matching uses the original server's 1000m acceptance limit.
/// Trip sharing uses its original 10000m server limit. Poorer positions are
/// visibly approximate; the customer confirms approximate pickup explicitly.
const double deligoPreciseAccuracy = 100;
const double deligoDispatchAccuracy = 1000;
const double deligoTrackingAccuracy = 10000;
const double deligoPreviewAccuracy = 10000;
const Duration deligoMaxFixAge = Duration(seconds: 30);

String? deligoGpsIssue({
  required double latitude,
  required double longitude,
  required double accuracy,
  required DateTime timestamp,
  required DateTime now,
  double maxAccuracy = deligoPreciseAccuracy,
}) {
  if (!latitude.isFinite || !longitude.isFinite ||
      !accuracy.isFinite || accuracy < 0) return 'invalid_location';
  if (latitude < 18 || latitude > 38 || longitude < -9 || longitude > 13) {
    return 'outside';
  }
  if (now.difference(timestamp).abs() > deligoMaxFixAge) return 'stale';
  if (accuracy > maxAccuracy) return 'accuracy';
  return null;
}

String? deligoPositionIssue(Position p, {
  required DateTime now,
  double maxAccuracy = deligoPreciseAccuracy,
}) => deligoGpsIssue(
  latitude: p.latitude, longitude: p.longitude, accuracy: p.accuracy,
  timestamp: p.timestamp, now: now, maxAccuracy: maxAccuracy,
);

bool deligoCanPreview(Position p, DateTime now) =>
    deligoPositionIssue(p, now: now, maxAccuracy: deligoPreviewAccuracy) == null;

class DeligoGpsFailure implements Exception {
  const DeligoGpsFailure(this.code, {this.accuracyMeters, this.preview});
  final String code;
  final int? accuracyMeters;
  final Position? preview;
}

/// Read *fresh* position updates for a bounded period rather than accept the
/// first cached/low-accuracy result. Android uses its normal fused provider
/// first, then the platform LocationManager if no precise fix was obtained.
/// All subscriptions are cancelled before returning or throwing.
/// No coordinates are sent to a server or logged by this helper.
Future<Position> deligoReadGps({
  required bool Function() isActive,
  Duration primaryBudget = const Duration(seconds: 8),
  Duration fallbackBudget = const Duration(seconds: 6),
  double? fallbackAccuracy,
  ValueChanged<Position>? onPreview,
}) async {
  final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  Position? last;
  final candidates = <Position>[];
  var providerFailed = false;

  Future<Position?> attempt(bool forceManager, Duration budget) async {
    if (!isActive()) throw const DeligoGpsFailure('cancelled');
    final result = Completer<Position?>();
    Timer? deadline, guard;
    StreamSubscription<Position>? subscription;
    void finish(Position? p) {
      if (!result.isCompleted) result.complete(p);
    }
    void fail(Object e, StackTrace stack) {
      if (result.isCompleted) return;
      if (e is PermissionDeniedException || e is LocationServiceDisabledException) {
        result.completeError(e, stack);
      } else {
        providerFailed = true;
        finish(null);
      }
    }

    try {
      final LocationSettings settings = android
        ? AndroidSettings(
            forceLocationManager: forceManager,
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 2),
          )
        : LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 0);
      subscription = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) {
          if (result.isCompleted) return;
          if (!isActive()) {
            finish(null);
            return;
          }
          last = p;
          final now = DateTime.now();
          if (deligoPositionIssue(p, now: now) == null) {
            finish(p);
            return;
          }
          if (deligoCanPreview(p, now)) {
            candidates.removeWhere((candidate) => !deligoCanPreview(candidate, now));
            candidates.add(p);
            if (candidates.length > 24) candidates.removeAt(0);
            onPreview?.call(p);
          }
        },
        onError: fail,
        onDone: () => finish(null),
        cancelOnError: true,
      );
      deadline = Timer(budget, () => finish(null));
      guard = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!isActive()) finish(null);
      });
      return await result.future;
    } on PermissionDeniedException {
      rethrow;
    } on LocationServiceDisabledException {
      rethrow;
    } catch (_) {
      providerFailed = true;
      return null;
    } finally {
      deadline?.cancel();
      guard?.cancel();
      await subscription?.cancel();
    }
  }

  if (android && isActive()) {
    try {
      final cached = await Geolocator.getLastKnownPosition().timeout(const Duration(seconds: 2));
      if (cached != null && isActive() && deligoCanPreview(cached, DateTime.now())) {
        last=cached;
        candidates.add(cached);
        onPreview?.call(cached);
      }
    } catch (_) { /* A cache is optional; always try a live provider. */ }
  }
  final primary = await attempt(false, primaryBudget);
  if (!isActive()) throw const DeligoGpsFailure('cancelled');
  if (primary != null && deligoPositionIssue(primary, now: DateTime.now()) == null) {
    return primary;
  }
  if (android) {
    final backup = await attempt(true, fallbackBudget);
    if (!isActive()) throw const DeligoGpsFailure('cancelled');
    if (backup != null && deligoPositionIssue(backup, now: DateTime.now()) == null) {
      return backup;
    }
  }
  final now = DateTime.now();
  final reading = last;
  candidates.removeWhere((candidate) => !deligoCanPreview(candidate, now));
  candidates.sort((a,b) {
    final accuracy = a.accuracy.compareTo(b.accuracy);
    return accuracy == 0 ? b.timestamp.compareTo(a.timestamp) : accuracy;
  });
  final usablePreview = candidates.isEmpty ? null : candidates.first;
  final allowed = fallbackAccuracy;
  if (usablePreview != null && allowed != null &&
      deligoPositionIssue(usablePreview, now: now, maxAccuracy: allowed) == null) {
    return usablePreview;
  }
  final readingIssue = reading == null
    ? (providerFailed ? 'unavailable' : 'timeout')
    : (deligoPositionIssue(reading, now: now) ?? 'timeout');
  final accuracy = usablePreview?.accuracy ?? reading?.accuracy;
  throw DeligoGpsFailure(
    usablePreview != null ? 'accuracy' : readingIssue,
    accuracyMeters: accuracy != null && accuracy.isFinite && accuracy >= 0
      ? accuracy.ceil() : null,
    preview: usablePreview,
  );
}
