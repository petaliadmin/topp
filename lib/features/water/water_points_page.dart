import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/topp_icons.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/health.dart';
import '../../domain/tracker.dart';

/// Forages, puits, mares et pâturages autour d'un de ses traceurs. Les
/// points partagés sont visibles des éleveurs à moins de 50 km, qui peuvent
/// signaler un forage à sec ou en panne.
class WaterPointsPage extends StatefulWidget {
  const WaterPointsPage({required this.store, super.key});

  final AppStore store;

  @override
  State<WaterPointsPage> createState() => _WaterPointsPageState();
}

class _WaterPointsPageState extends State<WaterPointsPage> {
  (Tracker, Fix)? _center;
  List<WaterPoint>? _points;
  String? _error;

  AppStore get _store => widget.store;

  List<(Tracker, Fix)> get _anchors => [
    for (final t in _store.trackers)
      if (_store.lastFixes[t.id] case final fix?) (t, fix),
  ];

  @override
  void initState() {
    super.initState();
    _center = _anchors.firstOrNull;
    _load();
  }

  Future<void> _load() async {
    final center = _center;
    if (center == null || !_store.hasAccount) return;
    try {
      final points = await _store.waterPoints(center.$2.lat, center.$2.lng);
      if (mounted) {
        setState(() {
          _points = points;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _add() async {
    final center = _center;
    if (center == null) return;
    final result = await showModalBottomSheet<(WaterKind, String, bool)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _WaterForm(where: center.$1.name),
      ),
    );
    if (result == null) return;
    final (kind, name, shared) = result;
    await _run(
      () => _store.addWaterPoint(
        kind: kind,
        name: name,
        lat: center.$2.lat,
        lng: center.$2.lng,
        shared: shared,
      ),
    );
  }

  Future<void> _actions(WaterPoint point) async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.directions_outlined),
              title: const Text('Itinéraire'),
              onTap: () => Navigator.pop(context, 'route'),
            ),
            for (final status in WaterStatus.values)
              ListTile(
                leading: Icon(
                  status == point.status
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text('Signaler : ${status.label.toLowerCase()}'),
                onTap: () => Navigator.pop(context, status),
              ),
            if (point.isOwn)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Supprimer'),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'route':
        await openWeb(
          context,
          'https://www.google.com/maps/dir/?api=1&destination=${point.lat},${point.lng}',
        );
      case 'delete':
        await _run(() => _store.deleteWaterPoint(point));
      case final WaterStatus status:
        await _run(() => _store.setWaterStatus(point, status));
    }
  }

  @override
  Widget build(BuildContext context) {
    final anchors = _anchors;
    final center = _center;
    final points = _points;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Points d’eau et pâturages')),
      floatingActionButton: center != null && _store.hasAccount
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Ajouter ici'),
              onPressed: _add,
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
          children: [
            if (!_store.hasAccount)
              const Text('Connectez-vous pour voir et partager les points d’eau.')
            else if (center == null)
              const Text('Il faut d’abord un traceur avec une position.')
            else ...[
              DropdownButtonFormField<String>(
                initialValue: center.$1.id,
                decoration: const InputDecoration(labelText: 'Autour de'),
                items: [
                  for (final (t, _) in anchors)
                    DropdownMenuItem(value: t.id, child: Text(t.name)),
                ],
                onChanged: (id) {
                  setState(() {
                    _center = anchors.firstWhere((a) => a.$1.id == id);
                    _points = null;
                  });
                  _load();
                },
              ),
              const SizedBox(height: 4),
              Text(
                '« Ajouter ici » place le point à la position de ${center.$1.name}.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              if (_error case final error?) Text(error),
              if (points == null && _error == null)
                const Center(child: CircularProgressIndicator())
              else if (points != null && points.isEmpty)
                const SoftCard(
                  child: Text(
                    'Aucun point d’eau connu à moins de 30 km. Ajoutez le '
                    'vôtre ; partagé, il aide les éleveurs voisins.',
                  ),
                ),
              for (final point in points ?? const <WaterPoint>[])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    point.kind == WaterKind.paturage
                        ? Icons.grass_rounded
                        : ToppIcons.eau,
                    color: point.status == WaterStatus.ok
                        ? scheme.primary
                        : scheme.error,
                  ),
                  title: Text(point.name),
                  subtitle: Text(
                    [
                      point.kind.label,
                      formatDistanceKm(point.distanceKm),
                      if (point.status != WaterStatus.ok)
                        '${point.status.label.toLowerCase()} '
                            '(${formatAge(point.statusAt, DateTime.now())})',
                      if (!point.shared) 'privé',
                    ].join(' · '),
                  ),
                  onTap: () => _actions(point),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String formatDistanceKm(double km) => km < 1
    ? 'à moins d’1 km'
    : 'à ${km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',')} km';

class _WaterForm extends StatefulWidget {
  const _WaterForm({required this.where});

  final String where;

  @override
  State<_WaterForm> createState() => _WaterFormState();
}

class _WaterFormState extends State<_WaterForm> {
  final _name = TextEditingController();
  WaterKind _kind = WaterKind.forage;
  bool _shared = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Nouveau point, à la position de ${widget.where}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final kind in WaterKind.values)
                ChoiceChip(
                  label: Text(kind.label),
                  selected: _kind == kind,
                  onSelected: (_) => setState(() => _kind = kind),
                ),
            ],
          ),
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nom',
              hintText: 'Forage de Dahra',
            ),
            onChanged: (_) => setState(() {}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Partager avec les éleveurs voisins'),
            subtitle: const Text('Visible à moins de 50 km, sans votre nom.'),
            value: _shared,
            onChanged: (v) => setState(() => _shared = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _name.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop((_kind, _name.text, _shared)),
            child: const Text('Ajouter'),
          ),
        ],
      ),
    ),
  );
}
