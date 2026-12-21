import 'package:flutter/material.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/phone_system.dart';
import '../map/tracker_details.dart' show startRecording;

/// Ce qui peut couper le suivi de ce téléphone, et comment le régler.
class ReliabilityCard extends StatelessWidget {
  const ReliabilityCard({required this.store, super.key});

  final AppStore store;

  Future<void> _allowNotifications() async {
    // Après deux refus, Android ne montre plus la fenêtre : on ouvre
    // directement les réglages.
    if (!await store.system.requestNotifications()) {
      await store.system.openNotificationSettings();
    }
    await store.refreshPhoneStatus();
  }

  @override
  Widget build(BuildContext context) {
    final status = store.phoneStatus;
    final advice = batteryAdvice(status?.manufacturer ?? '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (store.trackingInterrupted) ...[
          _InterruptedBanner(store: store),
          const SizedBox(height: 12),
        ],
        SoftCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (status != null) ...[
                _Check(
                  icon: Icons.notifications_active_outlined,
                  ok: status.notificationsAllowed,
                  title: status.notificationsAllowed
                      ? 'Notifications autorisées'
                      : 'Notifications bloquées',
                  body: status.notificationsAllowed
                      ? null
                      : 'Sans elles, vous ne voyez pas que le suivi tourne, '
                            'ni quand il s’arrête.',
                  action: status.notificationsAllowed
                      ? null
                      : ('Autoriser les notifications', _allowNotifications),
                ),
                _Check(
                  icon: Icons.battery_saver_outlined,
                  ok: !status.batteryOptimized,
                  title: status.batteryOptimized
                      ? 'Économie de batterie active'
                      : 'Batterie : Topp n’est pas limité',
                  body: status.batteryOptimized
                      ? 'Elle peut couper le suivi écran éteint. Choisissez Topp, puis '
                            '«\u00a0Sans restriction\u00a0» ou «\u00a0Ne pas optimiser\u00a0».'
                      : null,
                  action: status.batteryOptimized
                      ? ('Régler la batterie', store.system.openBatterySettings)
                      : null,
                ),
              ],
              _Check(
                icon: Icons.phone_android_outlined,
                title: status == null || status.manufacturer.isEmpty
                    ? 'Réglages de la marque'
                    : 'Réglages ${_brand(status.manufacturer)}',
                body: advice.tip,
                action: ('Voir le guide', () => openWeb(context, advice.guide)),
              ),
              const _Check(
                icon: Icons.restart_alt_rounded,
                title: 'Après un redémarrage',
                body:
                    'Topp vous prévient par une notification. Touchez-la pour '
                    'reprendre le suivi.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _brand(String manufacturer) => manufacturer.isEmpty
      ? manufacturer
      : manufacturer[0].toUpperCase() + manufacturer.substring(1).toLowerCase();
}

class _InterruptedBanner extends StatelessWidget {
  const _InterruptedBanner({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
        children: [
          Icon(Icons.location_disabled_rounded, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Le suivi s’est arrêté.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => startRecording(context, store),
            child: const Text('Reprendre'),
          ),
        ],
        ),
      ),
    );
  }
}

/// Une ligne : état, explication courte et action éventuelle.
class _Check extends StatelessWidget {
  const _Check({
    required this.icon,
    required this.title,
    this.ok,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;

  /// `null` pour une simple information.
  final bool? ok;
  final String? body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (ok) {
      true => scheme.online,
      false => scheme.warning,
      null => scheme.onSurfaceVariant,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              ok == true ? Icons.check_circle_rounded : icon,
              color: color,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (body case final body?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      body,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ),
                if (action case (final label, final onPressed))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: onPressed,
                      child: Text(label),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
