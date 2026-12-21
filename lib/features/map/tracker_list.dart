import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/app_domain.dart';
import '../../domain/place.dart';
import '../../domain/tracker.dart';
import '../herds/herds_page.dart';
import 'today_card.dart';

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
        Row(
          children: [
            Expanded(
              child: Text(
                needle.isEmpty ? store.activeDomain.listTitle : 'Résultats',
                style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            // En élevage, l'inventaire par troupeau est à portée de main.
            if (needle.isEmpty &&
                store.activeDomain == AppDomain.elevage &&
                store.hasAccount)
              TextButton.icon(
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: const Text('Inventaire'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => HerdsPage(store: store),
                  ),
                ),
              ),
          ],
        ),
        if (needle.isEmpty)
          if (fleetSummary(store) case final summary?)
            Text(
              summary,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
        const SizedBox(height: 8),
        if (store.trackers.isEmpty && needle.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(store.activeDomain.emptyText),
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
            child: Text(store.activeDomain.addLabel),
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
    final where = switch (fix) {
      null => 'En attente du premier signal',
      final f when stale => 'Vu ${formatAge(f.time, now)}',
      final f => capitalize(places.describe(f.lat, f.lng)),
    };
    final subtitle = tracker.stolen ? 'Déclaré volé · $where' : where;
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
        // Boîtier muet : « attention », le rouge est gardé pour les urgences.
        style: stale
            ? TextStyle(color: Theme.of(context).colorScheme.warning)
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
