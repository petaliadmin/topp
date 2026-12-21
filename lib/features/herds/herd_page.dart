import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/herd.dart';
import '../../domain/tracker.dart';
import '../map/tracker_list.dart';
import 'care_section.dart';
import 'herd_form.dart';

/// Fiche d'un troupeau : effectif, couverture par les colliers, nouvelles
/// de chaque collier, et réglages communs.
class HerdPage extends StatelessWidget {
  const HerdPage({required this.store, required this.herdId, super.key});

  final AppStore store;
  final String herdId;

  Future<void> _run(BuildContext context, Future<String?> Function() action) async {
    try {
      final message = await action();
      if (message != null && context.mounted) showMessage(context, message);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  Future<void> _edit(BuildContext context, Herd herd) async {
    final draft = await showHerdForm(context, herd: herd);
    if (draft == null || !context.mounted) return;
    await _run(context, () async {
      await store.saveHerd(draft, replacing: herd);
      return null;
    });
  }

  Future<void> _chooseCollars(BuildContext context, Herd herd) async {
    final chosen = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CollarPicker(
        collars: store.ownCollars,
        herds: store.herds,
        current: herd,
      ),
    );
    if (chosen == null || !context.mounted) return;
    await _run(context, () async {
      await store.setHerdCollars(herd, chosen);
      return null;
    });
  }

  Future<void> _copySettings(BuildContext context, Herd herd) async {
    final collars = store.collarsOf(herd);
    final from = await showDialog<Tracker>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Copier les réglages de…'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Zones, surveillance de nuit et protection contre le vol de ce '
              'collier remplaceront celles des autres colliers du troupeau.',
            ),
          ),
          for (final collar in collars)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, collar),
              child: Text(collar.name),
            ),
        ],
      ),
    );
    if (from == null || !context.mounted) return;
    await _run(context, () async {
      final n = await store.copyHerdSettings(herd, from);
      return n == 0
          ? 'Aucun autre collier à mettre à jour.'
          : 'Réglages appliqués à $n collier${n > 1 ? 's' : ''}.';
    });
  }

  Future<void> _delete(BuildContext context, Herd herd) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${herd.name} » ?'),
        content: const Text(
          'Les colliers restent suivis ; ils ne sont simplement plus '
          'regroupés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !context.mounted) return;
    await _run(context, () async {
      await store.deleteHerd(herd);
      if (context.mounted) Navigator.of(context).pop();
      return null;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final herd = store.herdById(herdId);
      if (herd == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('Ce troupeau n’existe plus.')),
        );
      }
      final collars = store.collarsOf(herd);
      final perCollar = herd.headsPerCollar;
      final now = DateTime.now();
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        appBar: AppBar(
          title: Text(herd.name),
          actions: [
            if (herd.isOwner)
              IconButton(
                tooltip: 'Modifier le troupeau',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(context, herd),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            SoftCard(
              child: Row(
                children: [
                  _Figure(value: '${herd.headCount}', label: herd.species.label),
                  _Figure(value: '${herd.collarCount}', label: 'colliers'),
                  _Figure(
                    value: perCollar == null ? '—' : '1/$perCollar',
                    label: 'collier par tête',
                  ),
                ],
              ),
            ),
            if (perCollar != null && perCollar > 25)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Un collier pour $perCollar têtes : un animal qui s’écarte '
                  'risque de passer inaperçu. Un pour vingt est un bon repère.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              herd.isolationM == null
                  ? 'Pas d’alerte d’animal isolé.'
                  : 'Alerte si un collier s’écarte des autres de plus de '
                        '${formatDistance(herd.isolationM!)}.',
            ),
            CareSection(store: store, herd: herd),
            const SectionTitle('Colliers'),
            if (collars.isEmpty)
              const Text('Aucun collier dans ce troupeau pour l’instant.'),
            for (final collar in collars)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(collar.type.icon),
                title: Text(collar.name),
                subtitle: Text(
                  switch (store.lastFixes[collar.id]) {
                    null => 'En attente du premier signal',
                    final fix =>
                      '${formatAge(fix.time, now)}'
                          '${now.difference(fix.time) > staleAfter ? ' · sans nouvelles' : ''}'
                          '${fix.battery == null ? '' : ' · batterie ${fix.battery} %'}',
                  },
                ),
              ),
            if (herd.isOwner) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.checklist),
                label: const Text('Choisir les colliers'),
                onPressed: () => _chooseCollars(context, herd),
              ),
              if (collars.length > 1)
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy_all_outlined),
                  label: const Text('Mêmes réglages pour tout le troupeau'),
                  onPressed: () => _copySettings(context, herd),
                ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _delete(context, herd),
                child: const Text('Supprimer le troupeau'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        Text(label, textAlign: TextAlign.center),
      ],
    ),
  );
}

/// Coche les colliers du troupeau ; un collier déjà dans un autre troupeau
/// le quittera.
class _CollarPicker extends StatefulWidget {
  const _CollarPicker({
    required this.collars,
    required this.herds,
    required this.current,
  });

  final List<Tracker> collars;
  final List<Herd> herds;
  final Herd current;

  @override
  State<_CollarPicker> createState() => _CollarPickerState();
}

class _CollarPickerState extends State<_CollarPicker> {
  late final Set<String> _chosen = {...widget.current.trackerIds};

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            'Colliers du troupeau',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        if (widget.collars.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('Ajoutez d’abord des colliers depuis l’onglet Ajouter.'),
          ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final collar in widget.collars)
                CheckboxListTile(
                  value: _chosen.contains(collar.id),
                  title: Text(collar.name),
                  subtitle: switch (collar.herdId) {
                    final id? when id != widget.current.id => Text(
                      'Dans « ${widget.herds.where((h) => h.id == id).firstOrNull?.name ?? 'un autre troupeau'} »',
                    ),
                    _ => null,
                  },
                  onChanged: (on) => setState(
                    () => (on ?? false)
                        ? _chosen.add(collar.id)
                        : _chosen.remove(collar.id),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(_chosen.toList()),
            child: Text('Garder ${_chosen.length} collier${_chosen.length > 1 ? 's' : ''}'),
          ),
        ),
      ],
    ),
  );
}
