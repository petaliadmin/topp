import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/geo.dart';
import '../../domain/tracker.dart';
import '../../domain/zone.dart';

/// Dessin d'une zone : chaque toucher sur la carte pose un coin.
///
/// Pensé pour un pouce sur un petit écran : pas de glisser-déposer, mais
/// « Annuler le dernier point » et « Tout effacer ».
class ZoneEditorPage extends StatefulWidget {
  const ZoneEditorPage({
    required this.store,
    required this.tracker,
    this.zone,
    super.key,
  });

  final AppStore store;
  final Tracker tracker;

  /// Zone à modifier ; nulle pour une nouvelle zone.
  final Zone? zone;

  @override
  State<ZoneEditorPage> createState() => _ZoneEditorPageState();
}

class _ZoneEditorPageState extends State<ZoneEditorPage> {
  static const _minAreaM2 = 200.0;

  late final List<ZonePoint> _points = [...?widget.zone?.points];
  late ZoneKind _kind = widget.zone?.kind ?? ZoneKind.allowed;
  late final _name = TextEditingController(
    text: widget.zone?.name ?? _defaultName(_kind),
  );
  late bool _nameTouched = widget.zone != null;
  bool _saving = false;

  String _defaultName(ZoneKind kind) => switch (kind) {
    ZoneKind.allowed => widget.store.activeDomain.allowedZone,
    ZoneKind.forbidden => widget.store.activeDomain.forbiddenZone,
  };

  /// Ce qui empêche d'enregistrer, dit simplement ; nul si tout va bien.
  String? get _problem {
    if (_points.length < 3) {
      return 'Touchez la carte pour poser au moins 3 coins '
          '(${_points.length}/3).';
    }
    if (polygonSelfIntersects(_points)) {
      return 'Deux bords se croisent : annulez le dernier point.';
    }
    if (polygonAreaM2(_points) < _minAreaM2) {
      return 'Zone trop petite : écartez davantage les coins.';
    }
    if (_name.text.trim().isEmpty) return 'Donnez un nom à la zone.';
    return null;
  }

  LatLng get _start {
    if (_points.isNotEmpty) {
      final lat = _points.map((p) => p.lat).reduce((a, b) => a + b);
      final lng = _points.map((p) => p.lng).reduce((a, b) => a + b);
      return LatLng(lat / _points.length, lng / _points.length);
    }
    final fix = widget.store.lastFixes[widget.tracker.id];
    return fix == null ? const LatLng(14.5, -14.9) : LatLng(fix.lat, fix.lng);
  }

  void _setKind(ZoneKind kind) => setState(() {
    _kind = kind;
    if (!_nameTouched) _name.text = _defaultName(kind);
  });

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.store.saveZone(
        widget.tracker,
        ZoneDraft(name: _name.text, kind: _kind, points: _points),
        replacing: widget.zone,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _kind == ZoneKind.allowed ? scheme.primary : scheme.error;
    final fix = widget.store.lastFixes[widget.tracker.id];
    final problem = _problem;
    final latLngs = [for (final p in _points) LatLng(p.lat, p.lng)];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.zone == null ? 'Nouvelle zone' : 'Modifier la zone'),
        actions: [
          IconButton(
            tooltip: 'Annuler le dernier point',
            icon: const Icon(Icons.undo),
            onPressed: _points.isEmpty
                ? null
                : () => setState(_points.removeLast),
          ),
          IconButton(
            tooltip: 'Tout effacer',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _points.isEmpty ? null : () => setState(_points.clear),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              options: MapOptions(
                initialCenter: _start,
                initialZoom: _points.isEmpty && fix == null ? 6.4 : 15,
                minZoom: 4,
                maxZoom: 18,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (_, point) => setState(
                  () => _points.add((lat: point.latitude, lng: point.longitude)),
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'sn.topp.app',
                  maxNativeZoom: 19,
                ),
                if (latLngs.length >= 3)
                  PolygonLayer(
                    polygons: [
                      Polygon(
                        points: latLngs,
                        color: color.withValues(alpha: 0.18),
                        borderColor: color,
                        borderStrokeWidth: 3,
                      ),
                    ],
                  )
                else if (latLngs.length == 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(points: latLngs, color: color, strokeWidth: 3),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (fix != null)
                      Marker(
                        point: LatLng(fix.lat, fix.lng),
                        width: 22,
                        height: 22,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.secondary,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.surface, width: 3),
                          ),
                        ),
                      ),
                    for (final (i, point) in latLngs.indexed)
                      Marker(
                        point: point,
                        width: 26,
                        height: 26,
                        child: CircleAvatar(
                          backgroundColor: color,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _kind == ZoneKind.allowed
                                  ? scheme.onPrimary
                                  : scheme.onError,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<ZoneKind>(
                    segments: [
                      ButtonSegment(
                        value: ZoneKind.allowed,
                        icon: const Icon(Icons.fence),
                        label: Text(widget.store.activeDomain.allowedZone),
                      ),
                      ButtonSegment(
                        value: ZoneKind.forbidden,
                        icon: const Icon(Icons.block),
                        label: Text(widget.store.activeDomain.forbiddenZone),
                      ),
                    ],
                    selected: {_kind},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _setKind(s.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _kind == ZoneKind.allowed
                        ? 'Alerte s’il en sort.'
                        : 'Alerte s’il y entre.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _name,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nom de la zone',
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() => _nameTouched = true),
                  ),
                  const SizedBox(height: 8),
                  if (problem != null)
                    Text(problem, style: TextStyle(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: problem == null && !_saving ? _save : null,
                    child: Text(_saving ? 'Enregistrement…' : 'Enregistrer la zone'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
