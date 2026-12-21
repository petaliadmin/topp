import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/phrases.dart';

class AlertsPage extends StatelessWidget {
  const AlertsPage({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Alertes')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        SegmentedButton<VoiceLanguage>(
          segments: const [
            ButtonSegment(value: VoiceLanguage.wolof, label: Text('Wolof')),
            ButtonSegment(value: VoiceLanguage.french, label: Text('Français')),
          ],
          selected: {store.language},
          onSelectionChanged: (s) => store.setLanguage(s.first),
        ),
        const SizedBox(height: 16),
        if (store.alerts.isEmpty)
          const SoftCard(
            padding: EdgeInsets.all(24),
            child: Text(
              'Tout va bien.\nLes sorties et entrées de zone, les '
              'déplacements de nuit et les appels au secours s’afficheront '
              'ici.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final alert in store.alerts)
          if (store.byId(alert.trackerId) case final tracker?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: IconTile(icon: tracker.type.icon),
              title: Text(
                alertPhrase(
                  tracker,
                  alert.kind,
                  zone: alert.zoneName,
                ).inLanguage(store.language),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${alertPhrase(tracker, alert.kind, zone: alert.zoneName).french}\n'
                '${formatAge(alert.time, DateTime.now())}, ${alert.place}',
              ),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: 'Écouter l’alerte',
                icon: const Icon(Icons.volume_up_outlined),
                onPressed: () => store.speak(
                  alertPhrase(tracker, alert.kind, zone: alert.zoneName),
                ),
              ),
            ),
      ],
    ),
  );
}
