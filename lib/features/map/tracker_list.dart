import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/place.dart';
import '../../domain/tracker.dart';

/// Au-delà, la position est signalée comme ancienne.
const staleAfter = Duration(minutes: 10);

class TrackerList extends StatelessWidget {
  const TrackerList({
    required this.store,
    required this.query,
    required this.controller,
    required this.onSelect,
    required this.onPlace,
    required this.onAdd,
    super.key,
  });

  final AppStore store;
  final String query;
  final ScrollController controller;
  final ValueChanged<Tracker> onSelect;
  final ValueChanged<Place> onPlace;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final needle = query.trim().toLowerCase();
    final trackers = store.trackers
        .where((t) => t.name.toLowerCase().contains(needle))
        .toList();
    final places = store.places.search(query);
    final theme = Theme.of(context).textTheme;

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const SheetHandle(),
        Text(
          needle.isEmpty ? 'Mes traceurs' : 'Résultats',
          style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (store.trackers.isEmpty && needle.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Aucun traceur pour l’instant. Commencez par suivre ce '
              'téléphone : c’est gratuit et sans matériel.',
            ),
          ),
        for (final tracker in trackers)
          _TrackerTile(
            tracker: tracker,
            fix: store.lastFixes[tracker.id],
            places: store.places,
            onTap: () => onSelect(tracker),
          ),
        for (final place in places)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const IconTile(icon: Icons.place_outlined),
            title: Text(capitalize(place.name)),
            subtitle: const Text('Lieu'),
            onTap: () => onPlace(place),
          ),
        if (needle.isNotEmpty && trackers.isEmpty && places.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Rien trouvé pour « ${query.trim()} ».'),
          ),
        if (needle.isEmpty) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onAdd,
            child: const Text('Ajouter un traceur'),
          ),
        ],
      ],
    );
  }
}

class _TrackerTile extends StatelessWidget {
  const _TrackerTile({
    required this.tracker,
    required this.fix,
    required this.places,
    required this.onTap,
  });

  final Tracker tracker;
  final Fix? fix;
  final PlaceIndex places;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fix = this.fix;
    final now = DateTime.now();
    final stale = fix != null && now.difference(fix.time) > staleAfter;
    final subtitle = switch (fix) {
      null => 'En attente du premier signal',
      final f when stale => 'Vu ${formatAge(f.time, now)}',
      final f => capitalize(places.describe(f.lat, f.lng)),
    };
    final trailing = fix == null || stale
        ? null
        : fix.speedKmh < 2
        ? 'Arrêt'
        : '${fix.speedKmh.round()} km/h';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: IconTile(icon: tracker.type.icon),
      title: Text(
        tracker.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: stale
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
      trailing: trailing == null
          ? null
          : Text(
              trailing,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
      onTap: onTap,
    );
  }
}
