import 'dart:async';
import 'dart:ui' show Color;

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
        // Repère monochrome, dessiné par tool/brand/generate_brand.py.
        notificationIcon: AndroidResource(name: 'ic_notification'),
        color: Color(0xFFFFC72C),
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

/// Demande l'accès à la position si besoin. Renvoie `null` s'il est accordé.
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

/// Position actuelle de ce téléphone, sans l'enregistrer.
///
/// Prend d'abord la dernière position connue pour répondre tout de suite,
/// puis une position fraîche si elle arrive en moins de 10 secondes.
Stream<Fix> currentPosition() async* {
  Fix toFix(Position p) => Fix(
    lat: p.latitude,
    lng: p.longitude,
    time: p.timestamp,
    heading: p.heading < 0 ? 0 : p.heading,
    accuracyM: p.accuracy,
  );
  final last = await Geolocator.getLastKnownPosition();
  if (last != null) yield toFix(last);
  try {
    yield toFix(
      await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      ),
    );
  } on Exception catch (_) {
    // Pas de position fraîche à temps : la dernière connue suffit.
  }
}
