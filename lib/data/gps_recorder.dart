import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/tracker.dart';

enum GpsProblem { serviceOff, denied, deniedForever }

/// Enregistre la position de ce téléphone.
///
/// Android affiche une notification permanente pendant l'enregistrement :
/// la personne sait toujours qu'elle est suivie.
class GpsRecorder {
  StreamSubscription<Position>? _subscription;

  bool get isRecording => _subscription != null;

  /// Renvoie `null` si l'enregistrement a démarré.
  Future<GpsProblem?> start({
    required void Function(Fix fix) onFix,
    required void Function() onStopped,
  }) async {
    if (isRecording) return null;
    if (await ensureLocationAccess() case final problem?) return problem;

    // 25 m ou 15 s : assez précis pour un trajet, économe en batterie.
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 25,
      intervalDuration: const Duration(seconds: 15),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Topp suit ce téléphone',
        notificationText: 'Ouvrez Topp pour arrêter à tout moment.',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    _subscription = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          (p) => onFix(
            Fix(
              lat: p.latitude,
              lng: p.longitude,
              time: p.timestamp,
              speedKmh: p.speed < 0 ? 0 : p.speed * 3.6,
              heading: p.heading < 0 ? 0 : p.heading,
              accuracyM: p.accuracy,
            ),
          ),
          onError: (Object _) {
            unawaited(stop());
            onStopped();
          },
        );
    return null;
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }
}

/// Vérifie la localisation et l'accord ; renvoie le problème, ou `null`.
Future<GpsProblem?> ensureLocationAccess() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return GpsProblem.serviceOff;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    return GpsProblem.deniedForever;
  }
  if (permission == LocationPermission.denied) return GpsProblem.denied;
  return null;
}

/// Une seule position, pour une demande d'aide. Null si le GPS ne répond
/// pas en 20 secondes (intérieur, ciel couvert).
Future<Fix?> currentFix() async {
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return Fix(
      lat: p.latitude,
      lng: p.longitude,
      time: p.timestamp,
      accuracyM: p.accuracy,
    );
  } on Exception catch (e) {
    debugPrint('Position introuvable : $e');
    return null;
  }
}
