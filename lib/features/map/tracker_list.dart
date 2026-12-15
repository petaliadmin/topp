import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/status.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/place.dart';
import '../../domain/tracker.dart';

export '../../core/status.dart' show staleAfter;

class TrackerList extends StatelessWidget {
  const TrackerList({
    required this.store,
    required this.query,
    required this.filter,
    required this.controller,
    required this.onSelect,
    required this.onPlace,
    required this.onAdd,
    super.key,
  });

  final AppStore store;
  final String query;

  /// Seuls les traceurs dans cet état sont listés, ou tous si nul.
  final TrackerStatus? filter;
  final ScrollController controller;
  final ValueChanged<Tracker> onSelect;
  final ValueChanged<Place> onPlace;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final needle = query.trim().toLowerCase();
    final trackers = store.trackers
        .where((t) => t.name.toLowerCase().contains(needle))
        .where(
          (t) =>
              filter == null ||
              TrackerStatus.of(store.lastFixes[t.id], now) == filter,
        )
        .toList();
    final places = store.places.search(query);
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const SheetHandle(),
        Text(
          needle.isEmpty ? 'Mes traceurs' : 'Résultats',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (needle.isEmpty && store.trackers.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(_summary(now), style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
        const SizedBox(height: 16),
        if (store.trackers.isEmpty && needle.isEmpty)
          const EmptyState(
            icon: Icons.radar,
            image: 'assets/images/empty_trackers.png',
            title: 'Rien à suivre pour l’instant',
            body:
                'Commencez par ce téléphone : c’est gratuit et sans matériel. '
                'Ajoutez ensuite une moto, un troupeau ou une pirogue.',
          ),
        for (final tracker in trackers)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _TrackerCard(
              tracker: tracker,
              fix: store.lastFixes[tracker.id],
              places: store.places,
              now: now,
              onTap: () => onSelect(tracker),
            ),
          ),
        if (places.isNotEmpty) ...[
          if (trackers.isNotEmpty) const SizedBox(height: 4),
          for (final place in places)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const IconTile(icon: Icons.place_outlined),
              title: Text(
                capitalize(place.name),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('Lieu'),
              trailing: const Icon(Icons.north_west, size: 20),
              onTap: () => onPlace(place),
            ),
        ],
        if (trackers.isEmpty && places.isEmpty && store.trackers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              needle.isEmpty
                  ? 'Aucun traceur « ${filter!.label.toLowerCase()} ».'
                  : 'Rien trouvé pour « ${query.trim()} ».',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        if (needle.isEmpty) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un traceur'),
          ),
        ],
      ],
    );
  }

  /// « 2 traceurs · 1 en route »
  String _summary(DateTime now) {
    final total = store.trackers.length;
    final moving = store.trackers
        .where(
          (t) =>
              TrackerStatus.of(store.lastFixes[t.id], now) ==
              TrackerStatus.moving,
        )
        .length;
    final base = '$total traceur${total > 1 ? 's' : ''}';
    return moving == 0 ? base : '$base · $moving en route';
  }
}

class _TrackerCard extends StatelessWidget {
  const _TrackerCard({
    required this.tracker,
    required this.fix,
    required this.places,
    required this.now,
    required this.onTap,
  });

  final Tracker tracker;
  final Fix? fix;
  final PlaceIndex places;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fix = this.fix;
    final scheme = Theme.of(context).colorScheme;
    final status = TrackerStatus.of(fix, now);
    final where = fix == null
        ? 'En attente du premier signal'
        : capitalize(places.describe(fix.lat, fix.lng));
    final muted = TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant);
    return OutlinedCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          TrackerAvatar(type: tracker.type, status: status),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tracker.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  where,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
                const SizedBox(height: 8),
                // Passe à la ligne sur les petits écrans.
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      status: status,
                      text: status == TrackerStatus.moving
                          ? status.short(fix, now)
                          : status.label,
                    ),
                    if (fix != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 3),
                          Text(formatClock(fix.time), style: muted),
                        ],
                      ),
                    if (fix?.battery case final battery?)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            battery < 20
                                ? Icons.battery_alert
                                : Icons.battery_std,
                            size: 15,
                            color: battery < 20
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                          Text('$battery %', style: muted),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
