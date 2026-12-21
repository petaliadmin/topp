import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/launch.dart';
import '../../core/map_tiles.dart';
import '../../core/theme.dart';
import '../../data/app_store.dart';
import '../../domain/geo.dart';
import '../../domain/place.dart';
import '../../domain/tracker.dart';
import '../../domain/zone.dart';
import 'tracker_details.dart';
import 'tracker_list.dart';

class MapPage extends StatefulWidget {
  const MapPage({
    required this.store,
    required this.selectedId,
    required this.onSelect,
    required this.onAdd,
    super.key,
  });

  final AppStore store;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final VoidCallback onAdd;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  static const _senegal = LatLng(14.5, -14.9);
  static const _sheetSize = 0.45;

  final _map = MapController();
  final _search = TextEditingController();
  Timer? _clock;
  List<Fix> _track = const [];
  DateTime? _trackEnd;
  bool _mapReady = false;

  /// Hauteur de l'écran sans la barre de navigation.
  double _height = 0;

  AppStore get _store => widget.store;

  Tracker? get _selected => switch (widget.selectedId) {
    final id? => _store.byId(id),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    // « il y a 5 min » et la zone probable changent avec le temps.
    _clock = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void didUpdateWidget(MapPage old) {
    super.didUpdateWidget(old);
    if (old.selectedId != widget.selectedId) {
      _track = const [];
      _trackEnd = null;
      final fix = _store.lastFixes[widget.selectedId];
      if (fix != null) _focus(LatLng(fix.lat, fix.lng), 14);
    }
    unawaited(_refreshTrack());
  }

  Future<void> _refreshTrack() async {
    final id = widget.selectedId;
    final last = _store.lastFixes[id]?.time;
    if (id == null || last == null || last == _trackEnd) return;
    _trackEnd = last;
    final track = await _store.todayTrack(id);
    if (mounted && widget.selectedId == id) setState(() => _track = track);
  }

  /// Centre [point] dans la partie de la carte que le panneau laisse visible.
  void _focus(LatLng point, double zoom) {
    if (!_mapReady) return;
    _map.move(point, zoom, offset: Offset(0, -_height * _sheetSize / 2.4));
  }

  void _showAll() {
    final fixes = _store.lastFixes.values.toList();
    if (fixes.isEmpty) return _focus(_senegal, 6.4);
    if (fixes.length == 1) {
      return _focus(LatLng(fixes.first.lat, fixes.first.lng), 13);
    }
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [for (final f in fixes) LatLng(f.lat, f.lng)],
        padding: EdgeInsets.fromLTRB(56, 130, 56, _height * _sheetSize + 60),
        maxZoom: 15,
      ),
    );
  }

  void _openPlace(Place place) {
    FocusScope.of(context).unfocus();
    _search.clear();
    setState(() {});
    _focus(LatLng(place.lat, place.lng), 13);
  }

  @override
  void dispose() {
    _clock?.cancel();
    _search.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _height = constraints.maxHeight;
      return _buildPage();
    },
  );

  Widget _buildPage() {
    final selected = _selected;
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onSelect(null);
      },
      child: Stack(
        children: [
          _buildMap(selected),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: selected == null
                  ? _SearchBar(
                      controller: _search,
                      onChanged: () => setState(() {}),
                    )
                  : _RoundButton(
                      icon: Icons.arrow_back,
                      label: 'Retour à la liste',
                      onPressed: () => widget.onSelect(null),
                    ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: _height * _sheetSize + 12,
            child: _RoundButton(
              icon: Icons.zoom_out_map,
              label: 'Voir tous les traceurs',
              onPressed: _showAll,
            ),
          ),
          _buildSheet(selected),
        ],
      ),
    );
  }

  Widget _buildSheet(Tracker? selected) => DraggableScrollableSheet(
    key: ValueKey(widget.selectedId),
    initialChildSize: _sheetSize,
    minChildSize: 0.16,
    maxChildSize: 0.86,
    snap: true,
    snapSizes: const [_sheetSize],
    builder: (context, controller) => Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 12,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: selected == null
          ? TrackerList(
              store: _store,
              query: _search.text,
              controller: controller,
              onSelect: (tracker) => widget.onSelect(tracker.id),
              onPlace: _openPlace,
              onAdd: widget.onAdd,
            )
          : TrackerDetails(
              store: _store,
              tracker: selected,
              track: _track,
              controller: controller,
              onRemoved: () => widget.onSelect(null),
            ),
    ),
  );

  static Color _zoneColor(Zone zone, ColorScheme scheme) =>
      zone.kind == ZoneKind.allowed ? scheme.primary : scheme.error;

  Widget _buildMap(Tracker? selected) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final selectedFix = _store.lastFixes[selected?.id];
    final fence = selected?.fence;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _senegal,
        initialZoom: 6.4,
        minZoom: 4,
        maxZoom: 18,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onMapReady: () {
          _mapReady = true;
          _showAll();
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'sn.topp.app',
          maxNativeZoom: 19,
          tileBuilder: toppTileBuilder,
        ),
        PolygonLayer(
          polygons: [
            for (final zone in selected?.zones ?? const <Zone>[])
              if (zone.isPolygon)
                Polygon(
                  points: [for (final p in zone.points) LatLng(p.lat, p.lng)],
                  color: _zoneColor(zone, scheme).withValues(alpha: 0.14),
                  borderColor: _zoneColor(zone, scheme),
                  borderStrokeWidth: 2.5,
                ),
          ],
        ),
        CircleLayer(
          circles: [
            for (final zone in selected?.zones ?? const <Zone>[])
              if (!zone.isPolygon && !zone.isPrimary)
                if (zone.center case final c?)
                  CircleMarker(
                    point: LatLng(c.lat, c.lng),
                    radius: (zone.radiusM ?? 0).toDouble(),
                    useRadiusInMeter: true,
                    color: _zoneColor(zone, scheme).withValues(alpha: 0.12),
                    borderColor: _zoneColor(zone, scheme),
                    borderStrokeWidth: 2,
                  ),
            if (fence != null)
              CircleMarker(
                point: LatLng(fence.lat, fence.lng),
                radius: fence.radiusKm * 1000,
                useRadiusInMeter: true,
                color: scheme.primary.withValues(alpha: 0.1),
                borderColor: scheme.primary,
                borderStrokeWidth: 2,
              ),
            if (selectedFix != null &&
                now.difference(selectedFix.time) > staleAfter)
              CircleMarker(
                point: LatLng(selectedFix.lat, selectedFix.lng),
                radius: probableRadiusKm(selectedFix, now) * 1000,
                useRadiusInMeter: true,
                color: scheme.error.withValues(alpha: 0.14),
                borderColor: scheme.error,
                borderStrokeWidth: 1.5,
              ),
          ],
        ),
        if (_track.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: [for (final f in _track) LatLng(f.lat, f.lng)],
                strokeWidth: 5,
                color: scheme.primary,
                borderStrokeWidth: 2,
                borderColor: scheme.surface,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final tracker in _store.trackers)
              if (_store.lastFixes[tracker.id] case final fix?)
                Marker(
                  point: LatLng(fix.lat, fix.lng),
                  width: 52,
                  height: 52,
                  child: _TrackerMarker(
                    tracker: tracker,
                    fix: fix,
                    isSelected: tracker.id == selected?.id,
                    isStale: now.difference(fix.time) > staleAfter,
                    onTap: () => widget.onSelect(tracker.id),
                  ),
                ),
          ],
        ),
        Align(
          alignment: Alignment.topRight,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: 78, right: 8),
              child: _Attribution(),
            ),
          ),
        ),
      ],
    );
  }
}

class _Attribution extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      onTap: () => openWeb(context, 'https://www.openstreetmap.org/copyright'),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text('© OpenStreetMap', style: TextStyle(fontSize: 11)),
      ),
    ),
  );
}

class _TrackerMarker extends StatelessWidget {
  const _TrackerMarker({
    required this.tracker,
    required this.fix,
    required this.isSelected,
    required this.isStale,
    required this.onTap,
  });

  final Tracker tracker;
  final Fix fix;
  final bool isSelected;
  final bool isStale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Vol : danger ; boîtier muet : attention ; sinon l'indigo de la marque.
    final color = tracker.stolen
        ? scheme.error
        : isStale
        ? scheme.warning
        : scheme.primary;
    return Semantics(
      button: true,
      label: tracker.name,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (fix.speedKmh >= 2 && !isStale)
              Transform.rotate(
                angle: fix.heading * pi / 180,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Icon(Icons.navigation, size: 15, color: color),
                ),
              ),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? color : scheme.surfaceContainerLowest,
                border: Border.all(
                  color: isSelected ? scheme.surfaceContainerLowest : color,
                  width: 3,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                tracker.type.icon,
                size: 18,
                color: isSelected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 4,
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(27),
    clipBehavior: Clip.antiAlias,
    child: TextField(
      controller: controller,
      onChanged: (_) => onChanged(),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Un traceur, une ville…',
        filled: false,
        border: InputBorder.none,
        focusedBorder: InputBorder.none,
        prefixIcon: const Icon(Icons.search),
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Effacer',
                icon: const Icon(Icons.close),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
              ),
      ),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 4,
    shape: const CircleBorder(),
    color: Theme.of(context).colorScheme.surface,
    child: IconButton(
      tooltip: label,
      iconSize: 24,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}
