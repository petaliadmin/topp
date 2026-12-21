import 'package:flutter/material.dart';

import '../../core/topp_icons.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/health.dart';
import '../../domain/herd.dart';
import '../../domain/tracker.dart';
import '../map/tracker_list.dart';
import 'care_section.dart';
import 'herd_form.dart';
import 'herd_page.dart';

/// Inventaire : chaque troupeau, son effectif et ses colliers sentinelles.
class HerdsPage extends StatelessWidget {
  const HerdsPage({required this.store, super.key});

  final AppStore store;

  Future<void> _create(BuildContext context) async {
    final draft = await showHerdForm(context);
    if (draft == null || !context.mounted) return;
    try {
      final herd = await store.saveHerd(draft);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HerdPage(store: store, herdId: herd.id),
        ),
      );
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mes troupeaux')),
    floatingActionButton: store.hasAccount
        ? FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Nouveau troupeau'),
            onPressed: () => _create(context),
          )
        : null,
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          if (!store.hasAccount)
            const SoftCard(
              child: Text('Connectez-vous pour regrouper vos colliers en troupeaux.'),
            )
          else if (store.herds.isEmpty)
            const SoftCard(
              child: Text(
                'Un troupeau compte toutes vos bêtes ; quelques colliers '
                'suffisent à le suivre. Un collier pour vingt têtes est '
                'souvent assez.',
              ),
            ),
          for (final herd in store.herds)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _HerdCard(
                herd: herd,
                collars: store.collarsOf(herd),
                lastFixes: store.lastFixes,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => HerdPage(store: store, herdId: herd.id),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _HerdCard extends StatelessWidget {
  const _HerdCard({
    required this.herd,
    required this.collars,
    required this.lastFixes,
    required this.onTap,
  });

  final Herd herd;
  final List<Tracker> collars;
  final Map<String, Fix> lastFixes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final silent = [
      for (final c in collars)
        if (lastFixes[c.id] == null ||
            now.difference(lastFixes[c.id]!.time) > staleAfter)
          c,
    ];
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: const Icon(ToppIcons.zebu),
        title: Text(
          herd.name,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            '${herd.headCount} ${herd.species.label.toLowerCase()}',
            switch (herd.collarCount) {
              0 => 'aucun collier',
              1 => '1 collier',
              final n => '$n colliers',
            },
            if (silent.isNotEmpty)
              '${silent.length} sans nouvelles',
            if (herd.nextCareDue case final due?)
              if (careUrgency(due, now) != CareUrgency.later)
                '${herd.nextCareLabel} : ${describeDue(due, now)}',
          ].join(' · '),
          style: silent.isEmpty &&
                  (herd.nextCareDue == null ||
                      careUrgency(herd.nextCareDue!, now) != CareUrgency.overdue)
              ? null
              : TextStyle(color: scheme.error),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
