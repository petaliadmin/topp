import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/app_domain.dart';
import '../../domain/day_stats.dart';
import '../../domain/tracker.dart';
import '../../domain/zone.dart';

/// « Aujourd'hui » : ce qui compte dans chaque domaine.
///
/// - Transport : kilomètres, temps de conduite, vitesse maximale.
/// - Agriculture : temps passé dans chaque parcelle.
/// - Pêche : en mer ou au quai, depuis quand.
/// - Famille : les arrivées et départs du jour.
/// - Élevage : distance parcourue en pâturant.
class TodayCard extends StatelessWidget {
  const TodayCard({
    required this.store,
    required this.tracker,
    required this.track,
    super.key,
  });

  final AppStore store;
  final Tracker tracker;
  final List<Fix> track;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = sinceMidnight(track, now);
    final drawn = [
      for (final z in tracker.zones)
        if (!z.isPrimary) z,
    ];
    final stats = DayStats.from(today, zones: drawn);
    final domain = store.activeDomain;
    final rows = switch (domain) {
      AppDomain.transport => [
        _Fact('Distance', formatKm(stats.distanceKm)),
        _Fact('En route', formatDuration(stats.movingMinutes)),
        _Fact('Vitesse max.', '${stats.maxSpeedKmh.round()} km/h'),
        if (stats.firstMove case final first?)
          _Fact('Premier départ', formatClock(first)),
      ],
      AppDomain.agriculture => [
        for (final zone in drawn)
          if (stats.minutesInZone[zone.id] case final minutes?)
            _Fact(zone.name ?? 'Parcelle', formatDuration(minutes)),
        _Fact('En mouvement', formatDuration(stats.movingMinutes)),
      ],
      AppDomain.peche => [
        _seaStatus(now),
        _Fact('Distance', formatKm(stats.distanceKm)),
      ],
      AppDomain.famille => [
        for (final alert in store.alerts.where(
          (a) =>
              a.trackerId == tracker.id &&
              (a.kind == AlertKind.arrived || a.kind == AlertKind.leftZone) &&
              !a.time.toLocal().isBefore(DateTime(now.year, now.month, now.day)),
        ))
          _Fact(
            formatClock(alert.time),
            '${alert.kind == AlertKind.arrived ? 'arrivé à' : 'parti de'} '
            '${alert.zoneName ?? 'la zone'}',
          ),
      ],
      AppDomain.elevage => [
        _Fact('Distance parcourue', formatKm(stats.distanceKm)),
        _Fact('En mouvement', formatDuration(stats.movingMinutes)),
      ],
    };
    if (rows.isEmpty && domain == AppDomain.famille) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'Aucune arrivée ni départ aujourd’hui. Dessinez la maison et '
          'l’école, avec « Prévenir aussi à l’arrivée ».',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Aujourd’hui'),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(row.label)),
                Text(
                  row.value,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Une pirogue est en mer quand elle est hors de son quai (une zone
  /// autorisée) ; « depuis » vient de l'alerte de sortie.
  _Fact _seaStatus(DateTime now) {
    final quays = [
      for (final z in tracker.zones)
        if (z.kind == ZoneKind.allowed) z,
    ];
    if (quays.isEmpty) return const _Fact('Quai', 'à dessiner');
    if (!quays.any((z) => z.isViolated)) return const _Fact('Position', 'au quai');
    final left = store.alerts
        .where((a) => a.trackerId == tracker.id && a.kind == AlertKind.leftZone)
        .firstOrNull;
    return _Fact(
      'En mer',
      left == null ? 'oui' : 'depuis ${formatClock(left.time)}',
    );
  }
}

class _Fact {
  const _Fact(this.label, this.value);

  final String label;
  final String value;
}

String formatKm(double km) => km < 1
    ? '${(km * 1000).round()} m'
    : '${km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',')} km';

String formatDuration(int minutes) => minutes < 60
    ? '$minutes min'
    : '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';

/// Résumé en tête de liste, selon le domaine : « 3 en route · 2 à l'arrêt ».
String? fleetSummary(AppStore store) {
  final trackers = store.trackers;
  if (trackers.length < 2) return null;
  final now = DateTime.now();
  bool fresh(Tracker t) {
    final fix = store.lastFixes[t.id];
    return fix != null && now.difference(fix.time) < const Duration(minutes: 10);
  }

  bool moving(Tracker t) =>
      fresh(t) && store.lastFixes[t.id]!.speedKmh >= DayStats.movingKmh;
  bool atSea(Tracker t) =>
      t.zones.any((z) => z.kind == ZoneKind.allowed && z.isViolated);
  bool hasQuay(Tracker t) => t.zones.any((z) => z.kind == ZoneKind.allowed);
  final stolen = trackers.where((t) => t.stolen).length;
  final domain = store.activeDomain;
  final parts = switch (domain) {
    AppDomain.transport => [
      '${trackers.where(moving).length} en route',
      '${trackers.where((t) => fresh(t) && !moving(t)).length} à l’arrêt',
    ],
    AppDomain.peche => [
      '${trackers.where(atSea).length} en mer',
      '${trackers.where((t) => hasQuay(t) && !atSea(t)).length} au quai',
    ],
    _ => ['${trackers.where(fresh).length} avec des nouvelles'],
  };
  final silent = trackers.where((t) => !fresh(t)).length;
  return [
    ...parts,
    if (silent > 0) '$silent sans nouvelles',
    if (stolen > 0) '$stolen déclaré${stolen > 1 ? 's' : ''} volé${stolen > 1 ? 's' : ''}',
  ].join(' · ');
}
