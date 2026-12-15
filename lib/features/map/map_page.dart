import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/launch.dart';
import '../../core/status.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/gps_recorder.dart';
import '../../domain/geo.dart';
import '../../domain/place.dart';
import '../../domain/tracker.dart';
import 'tracker_details.dart';
import 'tracker_list.dart';

/// Carte adoucie : les traceurs ressortent mieux, comme sur Airbnb.
const _mutedTiles = ColorFilter.matrix(<double>[
  0.685, 0.286, 0.029, 0, 6, //
  0.085, 0.886, 0.029, 0, 6, //
  0.085, 0.286, 0.629, 0, 6, //
  0, 0, 0, 1, 0,
]);

/// Couleurs inversées puis tournées de 180° : une carte de nuit lisible.
const _nightTiles = ColorFilter.matrix(<double>[
  0.574, -1.43, -0.144, 0, 235, //
  -0.426, -0.43, -0.144, 0, 235, //
  -0.426, -1.43, 0.856, 0, 235, //
  0, 0, 0, 1, 0,
]);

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
  TrackerStatus? _filter;

  /// Position de ce téléphone, affichée après un appui sur « Ma position ».
  Fix? _me;
  bool _locating = false;

  /// La carte garde le traceur choisi au centre, jusqu'au premier geste.
  bool _following = true;
  DateTime? _followedFix;

  /// Part de l'écran occupée par le panneau, pour y caler les boutons.
  final _extent = ValueNotifier<double>(_sheetSize);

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
    final fix = _store.lastFixes[widget.selectedId];
    if (old.selectedId != widget.selectedId) {
      _track = const [];
      _trackEnd = null;
      _following = true;
      _followedFix = fix?.time;
      _extent.value = _sheetSize;
      if (fix != null) _focus(LatLng(fix.lat, fix.lng), 14);
    } else if (_following && fix != null && fix.time != _followedFix) {
      // Nouvelle position du traceur suivi : la carte l'accompagne.
      _followedFix = fix.time;
      _focus(LatLng(fix.lat, fix.lng), _map.camera.zoom);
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
    _map.move(point, zoom, offset: Offset(0, -_height * _extent.value / 2.4));
  }

  void _zoom(double by) {
    if (!_mapReady) return;
    final camera = _map.camera;
    _map.move(camera.center, (camera.zoom + by).clamp(4.0, 18.0));
  }

  void _follow() {
    final fix = _store.lastFixes[widget.selectedId];
    if (fix == null) return;
    setState(() {
      _following = true;
      _followedFix = fix.time;
    });
    _focus(LatLng(fix.lat, fix.lng), math.max(_map.camera.zoom, 14));
  }

  /// Affiche ce téléphone sur la carte et s'y centre.
  Future<void> _locateMe() async {
    if (_locating) return;
    final problem = await ensureLocationAccess();
    if (!mounted) return;
    if (problem != null) {
      return showMessage(context, gpsProblemMessage(problem));
    }
    setState(() {
      _locating = true;
      _following = false;
    });
    try {
      // D'abord la dernière position connue, puis la fraîche : on suit les deux.
      await for (final fix in currentPosition()) {
        if (!mounted) return;
        setState(() => _me = fix);
        _focus(LatLng(fix.lat, fix.lng), math.max(_map.camera.zoom, 15));
      }
    } on Exception catch (e) {
      debugPrint('Position indisponible : $e');
    }
    if (!mounted) return;
    setState(() => _locating = false);
    if (_me == null) {
      showMessage(context, 'Position introuvable. Réessayez à découvert.');
    }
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
        padding: EdgeInsets.fromLTRB(56, 210, 56, _height * _sheetSize + 60),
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
    _extent.dispose();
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
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: selected == null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SearchBar(
                          controller: _search,
                          onChanged: () => setState(() {}),
                        ),
                        if (_store.trackers.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _FilterChips(
                            store: _store,
                            selected: _filter,
                            onChanged: (f) => setState(() => _filter = f),
                          ),
                        ],
                      ],
                    )
                  : Align(
                      alignment: Alignment.topLeft,
                      child: _RoundButton(
                        icon: Icons.arrow_back,
                        label: 'Retour à la liste',
                        onPressed: () => widget.onSelect(null),
                      ),
                    ),
            ),
          ),
          _buildControls(selected),
          _buildSheet(selected),
        ],
      ),
    );
  }

  /// Boutons posés sur la carte, juste au-dessus du panneau. Ils montent et
  /// descendent avec lui, et s'effacent quand il couvre presque tout.
  Widget _buildControls(Tracker? selected) => ValueListenableBuilder(
    valueListenable: _extent,
    builder: (context, extent, _) {
      final hidden = extent > 0.6;
      return Positioned.fill(
        child: IgnorePointer(
          ignoring: hidden,
          child: AnimatedOpacity(
            opacity: hidden ? 0 : 1,
            duration: const Duration(milliseconds: 180),
            child: Stack(
              children: [
                Positioned(
                  left: 16,
                  bottom: _height * extent + 72,
                  child: _ZoomButtons(
                    onZoomIn: () => _zoom(1),
                    onZoomOut: () => _zoom(-1),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: _height * extent + 14,
                  child: Column(
                    children: [
                      _RoundButton(
                        icon: _locating
                            ? Icons.location_searching
                            : _me == null
                            ? Icons.my_location_outlined
                            : Icons.my_location,
                        label: 'Ma position',
                        onPressed: _locateMe,
                      ),
                      const SizedBox(height: 10),
                      if (selected == null)
                        _RoundButton(
                          icon: Icons.center_focus_strong_outlined,
                          label: 'Voir tous les traceurs',
                          onPressed: _showAll,
                        )
                      else
                        _RoundButton(
                          icon: _following
                              ? Icons.navigation
                              : Icons.navigation_outlined,
                          label: _following
                              ? 'La carte suit ce traceur'
                              : 'Suivre ce traceur',
                          isActive: _following,
                          onPressed: _follow,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _buildSheet(Tracker? selected) =>
      NotificationListener<DraggableScrollableNotification>(
        onNotification: (n) {
          _extent.value = n.extent;
          return false;
        },
        child: DraggableScrollableSheet(
          key: ValueKey(widget.selectedId),
          initialChildSize: _sheetSize,
          minChildSize: 0.16,
          maxChildSize: 0.86,
          snap: true,
          snapSizes: const [_sheetSize],
          builder: (context, controller) {
            final theme = Theme.of(context);
            return DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(ToppRadius.sheet),
                ),
                boxShadow: floatingShadow(theme.brightness),
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(ToppRadius.sheet),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: selected == null
                      ? TrackerList(
                          store: _store,
                          query: _search.text,
                          filter: _filter,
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
                          me: _me,
                          onRemoved: () => widget.onSelect(null),
                        ),
                ),
              ),
            );
          },
        ),
      );

  Widget _buildMap(Tracker? selected) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final selectedFix = _store.lastFixes[selected?.id];
    final fence = selected?.fence;
    final visible = [
      for (final tracker in _store.trackers)
        if (_store.lastFixes[tracker.id] case final fix?)
          if (_filter == null ||
              tracker.id == selected?.id ||
              TrackerStatus.of(fix, now) == _filter)
            (tracker, fix),
    ];
    // Le traceur choisi passe au-dessus des autres.
    visible.sort(
      (a, b) =>
          (a.$1.id == selected?.id ? 1 : 0) - (b.$1.id == selected?.id ? 1 : 0),
    );
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _senegal,
        initialZoom: 6.4,
        minZoom: 4,
        maxZoom: 18,
        backgroundColor: scheme.surfaceContainerHighest,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, _) => FocusScope.of(context).unfocus(),
        // Un geste sur la carte reprend la main : elle ne suit plus le traceur.
        onPositionChanged: (_, hasGesture) {
          if (hasGesture && _following && widget.selectedId != null) {
            setState(() => _following = false);
          }
        },
        onMapReady: () {
          _mapReady = true;
          _showAll();
        },
      ),
      children: [
        ColorFiltered(
          colorFilter: theme.brightness == Brightness.dark
              ? _nightTiles
              : _mutedTiles,
          child: TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'sn.topp.app',
            maxNativeZoom: 19,
          ),
        ),
        CircleLayer(
          circles: [
            if (fence != null)
              CircleMarker(
                point: LatLng(fence.lat, fence.lng),
                radius: fence.radiusKm * 1000,
                useRadiusInMeter: true,
                color: scheme.online.withValues(alpha: 0.08),
                borderColor: scheme.online,
                borderStrokeWidth: 2,
              ),
            if (_me case final me? when (me.accuracyM ?? 0) > 0)
              CircleMarker(
                point: LatLng(me.lat, me.lng),
                radius: me.accuracyM!,
                useRadiusInMeter: true,
                color: ToppColors.blue.withValues(alpha: 0.1),
                borderColor: ToppColors.blue.withValues(alpha: 0.3),
                borderStrokeWidth: 1,
              ),
            if (selectedFix != null &&
                now.difference(selectedFix.time) > staleAfter)
              CircleMarker(
                point: LatLng(selectedFix.lat, selectedFix.lng),
                radius: probableRadiusKm(selectedFix, now) * 1000,
                useRadiusInMeter: true,
                color: scheme.error.withValues(alpha: 0.12),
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
                strokeWidth: 6,
                strokeCap: StrokeCap.round,
                strokeJoin: StrokeJoin.round,
                // Le trajet fonce vers la position actuelle.
                gradientColors: [
                  scheme.primary.withValues(alpha: 0.35),
                  scheme.primary,
                ],
                borderStrokeWidth: 3,
                borderColor: scheme.surface,
              ),
            ],
          ),
        if (_track.length > 1)
          MarkerLayer(
            markers: [
              Marker(
                point: LatLng(_track.first.lat, _track.first.lng),
                width: 18,
                height: 18,
                child: _TrackStart(color: scheme.primary),
              ),
            ],
          ),
        if (_me case final me?)
          MarkerLayer(
            markers: [
              Marker(
                point: LatLng(me.lat, me.lng),
                width: 26,
                height: 26,
                child: const _MeDot(),
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final (tracker, fix) in visible)
              Marker(
                point: LatLng(fix.lat, fix.lng),
                width: 120,
                height: 120,
                child: _TrackerMarker(
                  tracker: tracker,
                  fix: fix,
                  status: TrackerStatus.of(fix, now),
                  now: now,
                  isSelected: tracker.id == selected?.id,
                  onTap: () => widget.onSelect(tracker.id),
                ),
              ),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: _extent,
          // Comme les boutons, s'efface quand le panneau couvre la carte.
          builder: (context, extent, _) => AnimatedOpacity(
            opacity: extent > 0.6 ? 0 : 1,
            duration: const Duration(milliseconds: 180),
            child: Stack(
              children: [
                Scalebar(
                  alignment: Alignment.bottomLeft,
                  length: ScalebarLength.s,
                  padding: EdgeInsets.only(
                    left: 18,
                    bottom: _height * extent + 40,
                  ),
                  lineColor: scheme.onSurface,
                  textStyle: TextStyle(
                    fontFamily: 'Onest',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: 16,
                      bottom: _height * extent + 14,
                    ),
                    child: const _Attribution(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      onTap: () => openWeb(context, 'https://www.openstreetmap.org/copyright'),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text('© OpenStreetMap', style: TextStyle(fontSize: 11)),
      ),
    ),
  );
}

class _TrackStart extends StatelessWidget {
  const _TrackStart({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 4),
    ),
  );
}

/// Pastille du traceur. En route, un halo bat comme un pouls ; choisie, elle
/// passe en noir et affiche sa vitesse dans une bulle.
class _TrackerMarker extends StatefulWidget {
  const _TrackerMarker({
    required this.tracker,
    required this.fix,
    required this.status,
    required this.now,
    required this.isSelected,
    required this.onTap,
  });

  final Tracker tracker;
  final Fix fix;
  final TrackerStatus status;
  final DateTime now;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_TrackerMarker> createState() => _TrackerMarkerState();
}

class _TrackerMarkerState extends State<_TrackerMarker>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  bool get _isMoving => widget.status == TrackerStatus.moving;

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(_TrackerMarker old) {
    super.didUpdateWidget(old);
    _syncPulse();
  }

  void _syncPulse() {
    if (_isMoving && !_pulse.isAnimating) {
      unawaited(_pulse.repeat());
    } else if (!_isMoving && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.status.color(scheme);
    final selected = widget.isSelected;
    final fill = selected ? ToppColors.ink : Colors.white;
    final size = selected ? 46.0 : 38.0;
    return Semantics(
      button: true,
      label: widget.tracker.name,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (_isMoving)
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) => Container(
                width: size + 46 * _pulse.value,
                height: size + 46 * _pulse.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.28 * (1 - _pulse.value)),
                ),
              ),
            ),
          if (_isMoving)
            Transform.rotate(
              angle: widget.fix.heading * pi / 180,
              child: SizedBox(
                width: size + 24,
                height: size + 24,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Icon(Icons.navigation, size: 16, color: color),
                ),
              ),
            ),
          GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: Border.all(
                  color: selected ? ToppColors.sun : color,
                  width: 3,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                widget.tracker.type.icon,
                size: selected ? 22 : 19,
                color: selected ? Colors.white : ToppColors.ink,
              ),
            ),
          ),
          if (selected)
            Positioned(
              bottom: 120 / 2 + size / 2 + 6,
              child: _SpeedBubble(
                text: widget.status.short(widget.fix, widget.now),
                color: color,
              ),
            ),
        ],
      ),
    );
  }
}

/// Bulle au-dessus du traceur choisi : vitesse, arrêt ou âge du signal.
class _SpeedBubble extends StatelessWidget {
  const _SpeedBubble({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: ToppColors.ink,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// Filtres sous la recherche, comme les catégories de Google Maps.
class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.store,
    required this.selected,
    required this.onChanged,
  });

  final AppStore store;
  final TrackerStatus? selected;
  final ValueChanged<TrackerStatus?> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final counts = <TrackerStatus, int>{};
    for (final t in store.trackers) {
      final status = TrackerStatus.of(store.lastFixes[t.id], now);
      counts[status] = (counts[status] ?? 0) + 1;
    }
    final options = <(TrackerStatus?, String, IconData)>[
      (null, 'Tous', Icons.layers_outlined),
      for (final s in [
        TrackerStatus.moving,
        TrackerStatus.stopped,
        TrackerStatus.offline,
      ])
        if ((counts[s] ?? 0) > 0) (s, '${s.label} · ${counts[s]}', s.icon),
    ];
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (status, label, icon) = options[i];
          final isOn = selected == status;
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: floatingShadow(Theme.of(context).brightness),
            ),
            child: FilterChip(
              selected: isOn,
              showCheckmark: false,
              side: BorderSide.none,
              avatar: Icon(
                icon,
                size: 17,
                color: isOn
                    ? scheme.surface
                    : status?.color(scheme) ?? scheme.onSurface,
              ),
              label: Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isOn ? scheme.surface : scheme.onSurface,
                ),
              ),
              onSelected: (_) => onChanged(isOn ? null : status),
            ),
          );
        },
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(30),
        boxShadow: floatingShadow(theme.brightness),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          // Marque de l'application, à la manière du « G » de Google Maps.
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset('assets/images/logo.png', width: 40),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: (_) => onChanged(),
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                hintText: 'Un traceur, une ville…',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 18,
                ),
                suffixIcon: controller.text.isEmpty
                    ? const Icon(Icons.search)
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
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isActive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: floatingShadow(theme.brightness),
      ),
      child: Material(
        shape: const CircleBorder(),
        color: isActive
            ? theme.colorScheme.onSurface
            : theme.colorScheme.surface,
        child: IconButton(
          tooltip: label,
          iconSize: 24,
          constraints: const BoxConstraints.tightFor(width: 52, height: 52),
          icon: Icon(icon),
          color: isActive ? theme.colorScheme.surface : null,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// Zoom avant et arrière, pour une main ou quand le pincement est difficile.
class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({required this.onZoomIn, required this.onZoomOut});

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const size = BoxConstraints.tightFor(width: 44, height: 44);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: floatingShadow(theme.brightness),
      ),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            IconButton(
              tooltip: 'Zoomer',
              constraints: size,
              icon: const Icon(Icons.add),
              onPressed: onZoomIn,
            ),
            Container(
              width: 24,
              height: 1,
              color: theme.colorScheme.outlineVariant,
            ),
            IconButton(
              tooltip: 'Dézoomer',
              constraints: size,
              icon: const Icon(Icons.remove),
              onPressed: onZoomOut,
            ),
          ],
        ),
      ),
    );
  }
}

/// Point bleu de ce téléphone, comme sur toutes les cartes.
class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Ma position',
    child: Container(
      decoration: BoxDecoration(
        color: ToppColors.blue,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: const [
          BoxShadow(color: Color(0x552257FF), blurRadius: 10, spreadRadius: 4),
        ],
      ),
    ),
  );
}
