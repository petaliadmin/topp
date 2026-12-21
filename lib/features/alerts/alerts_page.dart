import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/phrases.dart';
import '../../domain/tracker.dart';
import '../community/community_page.dart';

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
        if (store.communityAlerts.any((a) => !a.isOwn)) ...[
          const SectionTitle('Autour de vous'),
          for (final alert in store.communityAlerts)
            if (!alert.isOwn) CommunityAlertTile(alert: alert),
          const SectionTitle('Mes traceurs'),
        ],
        for (final alert in store.alerts)
          if (store.byId(alert.trackerId) case final tracker?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _SeverityIcon(
                severity: alert.kind.severity,
                icon: tracker.type.icon,
              ),
              title: Text(
                alertPhrase(
                  tracker,
                  alert.kind,
                  zone: alert.zoneName,
                ).inLanguage(store.language),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${alert.kind.severity.label} · '
                '${alertPhrase(tracker, alert.kind, zone: alert.zoneName).french}'
                '${alert.detail == null ? '' : ' (${alert.detail})'}\n'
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

/// Icône du traceur sur fond coloré selon la gravité : rouge pour un vol
/// probable, ambre à vérifier, neutre pour une information.
class _SeverityIcon extends StatelessWidget {
  const _SeverityIcon({required this.severity, required this.icon});

  final AlertSeverity severity;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (severity) {
      AlertSeverity.critical => (scheme.errorContainer, scheme.onErrorContainer),
      AlertSeverity.warning => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      AlertSeverity.info => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    return Semantics(
      label: severity.label,
      child: Container(
        width: 52,
        height: 48,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: foreground),
      ),
    );
  }
}
