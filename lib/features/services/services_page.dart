import 'package:flutter/material.dart';

import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../community/community_page.dart';
import '../water/water_points_page.dart';
import 'landmarks_page.dart';
import 'tontine_page.dart';

/// Les outils autour du suivi : repères personnels et tontine.
class ServicesPage extends StatelessWidget {
  const ServicesPage({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Services')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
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
          icon: Icons.water_drop_outlined,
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
      ],
    ),
  );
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
