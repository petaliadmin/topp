import 'package:flutter/material.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/topp_icons.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/app_domain.dart';
import '../../domain/services.dart';
import '../community/community_page.dart';
import '../water/water_points_page.dart';
import 'landmarks_page.dart';
import 'service_sheets.dart';
import 'tontine_page.dart';

/// Les outils autour du suivi : repères, entraide entre éleveurs, points
/// d'eau, dépannage et entretien des véhicules, achat et pose de traceurs,
/// tontine. Les demandes partent par WhatsApp, relues avant l'envoi.
class ServicesPage extends StatelessWidget {
  const ServicesPage({required this.store, super.key});

  final AppStore store;

  /// Dépannage et entretien : pour qui suit un véhicule.
  bool get _hasVehicles =>
      store.activeDomain == AppDomain.transport ||
      store.trackers.any((t) => canBeTowed(t.type));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Services')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (_hasVehicles) ...[
          _AssistanceCard(store: store),
          const SizedBox(height: 12),
        ],
        _Entry(
          icon: Icons.bookmark_outline,
          title: 'Mes repères',
          subtitle: store.landmarks.isEmpty
              ? 'Le champ, le quai, la maison : Topp s’en sert pour dire où '
                    'sont vos traceurs.'
              : '${store.landmarks.length} repère'
                    '${store.landmarks.length > 1 ? 's' : ''} enregistré'
                    '${store.landmarks.length > 1 ? 's' : ''}',
          page: () => LandmarksPage(store: store),
        ),
        const SizedBox(height: 12),
        _Entry(
          icon: Icons.campaign_outlined,
          title: 'Alerte entre éleveurs',
          subtitle: store.communityWatch == null
              ? 'Être prévenu des vols signalés autour de vous.'
              : 'Inscrit, rayon ${store.communityWatch!.radiusKm} km',
          page: () => CommunityPage(store: store),
        ),
        const SizedBox(height: 12),
        _Entry(
          icon: ToppIcons.eau,
          title: 'Points d’eau et pâturages',
          subtitle: 'Forages, puits et mares autour de vous, partagés entre '
              'éleveurs.',
          page: () => WaterPointsPage(store: store),
        ),
        const SizedBox(height: 12),
        _Entry(
          icon: Icons.groups_outlined,
          title: 'Tontine GPS',
          subtitle: 'Équiper tout le groupe en cotisant un peu chaque jour.',
          page: () => const TontinePage(),
        ),
        if (_hasVehicles) ...[
          const SectionTitle('Entretien et démarches'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final service in CarService.values)
                ActionChip(
                  avatar: Icon(carServiceIcon(service), size: 18),
                  label: Text(service.label),
                  onPressed: () => showServiceSheet(
                    context,
                    CarServiceSheet(store: store, service: service),
                  ),
                ),
            ],
          ),
        ],
        const SectionTitle('Acheter un traceur'),
        for (final offer in GpsOffer.values) ...[
          _Action(
            icon: offer.type.icon,
            title: offer.label,
            subtitle: offer.pitch,
            action: 'Prix',
            onTap: () =>
                openWhatsApp(context, quoteMessage(offer), phone: servicePhone),
          ),
          const SizedBox(height: 8),
        ],
        _Action(
          icon: Icons.build_circle_outlined,
          title: 'Faire poser un boîtier',
          subtitle: 'Un technicien vient poser et cacher le traceur.',
          action: 'Demander',
          onTap: () => showServiceSheet(context, const InstallationSheet()),
        ),
        const SizedBox(height: 16),
        Text(
          'Les demandes partent par WhatsApp : vous lisez le message avant de '
          'l’envoyer. Aucun prix n’est affiché ici : le vendeur répond.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );
}

/// Le besoin le plus urgent, en haut : une panne sur la route.
class _AssistanceCard extends StatelessWidget {
  const _AssistanceCard({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sos_rounded, color: scheme.error),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'En panne sur la route ?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Envoyez votre position au dépanneur.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in Assistance.values)
                ActionChip(
                  avatar: Icon(assistanceIcon(kind), size: 18),
                  label: Text(kind.label),
                  onPressed: () => showServiceSheet(
                    context,
                    AssistanceSheet(store: store, kind: kind),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Une ligne qui déclenche une demande (prix, pose).
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: Text(
          action,
          style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget Function() page;

  @override
  Widget build(BuildContext context) => SoftCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => page())),
    ),
  );
}
