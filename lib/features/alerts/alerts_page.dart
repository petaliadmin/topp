import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/phrases.dart';
import '../../domain/tracker.dart';

class AlertsPage extends StatelessWidget {
  const AlertsPage({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Alertes')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Text(
          'Langue de la voix',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<VoiceLanguage>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: VoiceLanguage.wolof,
              label: Text('Wolof'),
              icon: Icon(Icons.record_voice_over_outlined),
            ),
            ButtonSegment(value: VoiceLanguage.french, label: Text('Français')),
          ],
          selected: {store.language},
          onSelectionChanged: (s) => store.setLanguage(s.first),
        ),
        const SizedBox(height: 20),
        if (store.alerts.isEmpty)
          EmptyState(
            icon: Icons.verified_user_outlined,
            image: 'assets/images/all_good.png',
            color: Theme.of(context).colorScheme.online,
            title: 'Tout va bien',
            body:
                'Les sorties de zone et les appels au secours s’afficheront '
                'ici, et seront lus à voix haute.',
          ),
        for (final alert in store.alerts)
          if (store.byId(alert.trackerId) case final tracker?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _AlertCard(store: store, tracker: tracker, alert: alert),
            ),
      ],
    ),
  );
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({
    required this.store,
    required this.tracker,
    required this.alert,
  });

  final AppStore store;
  final Tracker tracker;
  final TrackerAlert alert;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final phrase = alertPhrase(tracker, alert.kind);
    final (color, icon, tag) = switch (alert.kind) {
      AlertKind.sos => (scheme.error, Icons.sos, 'SOS'),
      AlertKind.leftZone => (scheme.warning, Icons.wrong_location, 'Zone'),
    };
    return OutlinedCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      tag.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11.5,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                    Text(
                      '  ·  ${formatAge(alert.time, DateTime.now())}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  phrase.inLanguage(store.language),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (store.language != VoiceLanguage.french)
                  Text(
                    phrase.french,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        alert.place,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Écouter l’alerte',
            icon: const Icon(Icons.volume_up_outlined),
            onPressed: () => store.speak(phrase),
          ),
        ],
      ),
    );
  }
}
