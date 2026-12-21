import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/theft.dart';
import '../../domain/tracker.dart';

/// Rayons proposés pour l'alerte entre éleveurs.
const watchRadii = [10, 20, 50];

/// Alerte entre éleveurs : être prévenu des vols signalés autour de soi,
/// sans jamais voir le nom ni le numéro de la victime.
class CommunityPage extends StatefulWidget {
  const CommunityPage({required this.store, super.key});

  final AppStore store;

  @override
  State<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends State<CommunityPage> {
  bool _busy = false;

  AppStore get _store => widget.store;

  /// Les traceurs qui ont une position : on s'inscrit autour de l'un d'eux.
  List<(Tracker, Fix)> get _anchors => [
    for (final t in _store.trackers)
      if (_store.lastFixes[t.id] case final fix?) (t, fix),
  ];

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _subscribe({int? radiusKm}) async {
    final anchors = _anchors;
    if (anchors.isEmpty) {
      showMessage(context, 'Il faut d’abord un traceur avec une position.');
      return;
    }
    final anchor = anchors.length == 1
        ? anchors.first
        : await showDialog<(Tracker, Fix)>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Être prévenu autour de…'),
              children: [
                for (final a in anchors)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, a),
                    child: Text(a.$1.name),
                  ),
              ],
            ),
          );
    if (anchor == null) return;
    await _run(
      () => _store.setCommunityWatch(
        CommunityWatch(
          lat: anchor.$2.lat,
          lng: anchor.$2.lng,
          radiusKm: radiusKm ?? _store.communityWatch?.radiusKm ?? 20,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Alerte entre éleveurs')),
    body: ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final watch = _store.communityWatch;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            const SoftCard(
              child: Text(
                'Quand un éleveur inscrit déclare un vol, ceux qui sont '
                'autour sont prévenus : l’espèce, la zone à 1 km près et la '
                'direction prise. Jamais de nom ni de numéro. Votre propre '
                'position est elle aussi arrondie au kilomètre.',
              ),
            ),
            const SizedBox(height: 12),
            if (!_store.hasAccount)
              const Text('Connectez-vous pour vous inscrire.')
            else if (watch == null)
              FilledButton.icon(
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Être prévenu des vols autour de moi'),
                onPressed: _busy ? null : () => _subscribe(),
              )
            else ...[
              const Text('Rayon surveillé'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final km in watchRadii)
                    ChoiceChip(
                      label: Text('$km km'),
                      selected: watch.radiusKm == km,
                      onSelected: _busy
                          ? null
                          : (_) => _run(
                              () => _store.setCommunityWatch(
                                CommunityWatch(
                                  lat: watch.lat,
                                  lng: watch.lng,
                                  radiusKm: km,
                                ),
                              ),
                            ),
                    ),
                ],
              ),
              TextButton(
                onPressed: _busy ? null : () => _subscribe(),
                child: const Text('Changer de point central'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run(_store.stopCommunityWatch),
                child: const Text('Ne plus être prévenu'),
              ),
              const SectionTitle('Signalements des 48 dernières heures'),
              if (_store.communityAlerts.isEmpty)
                const Text('Aucun vol signalé autour de vous.'),
              for (final alert in _store.communityAlerts)
                CommunityAlertTile(alert: alert),
            ],
          ],
        );
      },
    ),
  );
}

class CommunityAlertTile extends StatelessWidget {
  const CommunityAlertTile({required this.alert, super.key});

  final CommunityAlert alert;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        alert.stolen ? Icons.campaign : Icons.check_circle_outline,
        color: alert.stolen ? scheme.error : scheme.primary,
      ),
      title: Text(alert.french),
      subtitle: Text(
        '${formatAge(alert.createdAt, DateTime.now())}'
        '${alert.isOwn ? ' · votre déclaration' : ''}',
      ),
    );
  }
}
