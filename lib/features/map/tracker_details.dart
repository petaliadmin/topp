import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/status.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/gps_recorder.dart';
import '../../domain/geo.dart';
import '../../domain/phrases.dart';
import '../../domain/tracker.dart';
import '../reliability/reliability_card.dart';

class TrackerDetails extends StatelessWidget {
  const TrackerDetails({
    required this.store,
    required this.tracker,
    required this.track,
    required this.controller,
    required this.onRemoved,
    this.me,
    super.key,
  });

  final AppStore store;
  final Tracker tracker;
  final List<Fix> track;
  final ScrollController controller;
  final VoidCallback onRemoved;

  /// Position de ce téléphone, si connue : pour dire à quelle distance on est.
  final Fix? me;

  Fix? get _fix => store.lastFixes[tracker.id];

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        const SheetHandle(),
        _Header(tracker: tracker, fix: fix),
        if (tracker.isThisPhone) ...[
          const SizedBox(height: 16),
          _RecordButton(store: store),
          const SectionTitle('Fiabilité du suivi'),
          ReliabilityCard(store: store),
        ],
        if (fix != null) ...[
          const SizedBox(height: 18),
          _buildActions(context, fix),
          const SizedBox(height: 14),
          _buildFacts(context, fix),
          const SizedBox(height: 14),
          _buildPlace(context, fix),
          if (track.length > 1) ..._buildTrack(context),
          const SectionTitle('Sécurité'),
          OutlinedCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
            child: _FenceEditor(store: store, tracker: tracker, fix: fix),
          ),
        ],
        const SectionTitle('Appareil'),
        OutlinedCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(label: 'Type', value: tracker.protocol.label),
              _InfoRow(label: 'Port', value: '${tracker.protocol.port}'),
              _InfoRow(
                label: 'Identifiant',
                value: tracker.identifier,
                selectable: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _confirmRemoval(context),
          label: const Text('Retirer ce traceur'),
        ),
      ],
    );
  }

  Widget _buildActions(BuildContext context, Fix fix) => Row(
    children: [
      _Action(
        icon: Icons.volume_up_outlined,
        label: 'Écouter',
        onPressed: () {
          final near = store.places.nearest(fix.lat, fix.lng);
          if (near != null) store.speak(positionPhrase(tracker, near));
        },
      ),
      const SizedBox(width: 8),
      _Action(
        icon: Icons.directions_outlined,
        label: 'Itinéraire',
        onPressed: () => openDirections(context, fix),
      ),
      const SizedBox(width: 8),
      _Action(
        icon: Icons.ios_share,
        label: 'WhatsApp',
        style: _ActionStyle.primary,
        onPressed: () => openWhatsApp(context, _shareText(fix)),
      ),
      const SizedBox(width: 8),
      _Action(
        icon: Icons.emergency_share_outlined,
        label: 'SOS',
        style: _ActionStyle.danger,
        onPressed: () => _confirmSos(context, fix),
      ),
    ],
  );

  String _shareText(Fix fix) =>
      '${tracker.name} est ${store.places.describe(fix.lat, fix.lng)} '
      '(vu à ${formatClock(fix.time)}).\n${mapLink(fix)}';

  /// Le repère, en français et en wolof, comme on le dirait au téléphone.
  Widget _buildPlace(BuildContext context, Fix fix) {
    final scheme = Theme.of(context).colorScheme;
    final near = store.places.nearest(fix.lat, fix.lng);
    return SoftCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: ToppColors.sun,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.place, color: ToppColors.ink, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  capitalize(store.places.describe(fix.lat, fix.lng)),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (near != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '« ${positionPhrase(tracker, near).wolof} »',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (me case final me? when !tracker.isThisPhone) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.near_me, size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Text(
                        '${formatKm(distanceKm(me.lat, me.lng, fix.lat, fix.lng))} '
                        'de vous',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFacts(BuildContext context, Fix fix) {
    final scheme = Theme.of(context).colorScheme;
    final battery = fix.battery;
    return Row(
      children: [
        _Fact(
          icon: Icons.speed,
          value: '${fix.speedKmh.round()}',
          unit: 'km/h',
          label: 'Vitesse',
        ),
        const SizedBox(width: 10),
        _Fact(
          icon: Icons.route_outlined,
          value: formatKm(trackLengthKm(track)).replaceFirst(' km', ''),
          unit: 'km',
          label: 'En 24 h',
        ),
        const SizedBox(width: 10),
        _Fact(
          icon: battery != null && battery < 20
              ? Icons.battery_alert
              : Icons.battery_std,
          value: battery == null ? '—' : '$battery',
          unit: battery == null ? '' : '%',
          label: 'Batterie',
          color: battery != null && battery < 20 ? scheme.error : null,
        ),
      ],
    );
  }

  /// Frise départ → maintenant, comme le suivi d'une course.
  List<Widget> _buildTrack(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final start = track.first;
    final end = track.last;
    Widget stop(Fix fix, {required bool isEnd}) => Row(
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isEnd ? scheme.primary : scheme.surface,
            border: Border.all(color: scheme.primary, width: 4),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            capitalize(store.places.describe(fix.lat, fix.lng)),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: isEnd ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          formatClock(fix.time),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: isEnd ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return [
      SectionTitle(
        'Trajet des dernières 24 h',
        trailing: Text(
          formatKm(trackLengthKm(track)),
          style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary),
        ),
      ),
      OutlinedCard(
        child: Column(
          children: [
            stop(start, isEnd: false),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 3,
                height: 26,
                margin: const EdgeInsets.only(left: 6.5),
                color: scheme.primary.withValues(alpha: 0.35),
              ),
            ),
            stop(end, isEnd: true),
          ],
        ),
      ),
    ];
  }

  Future<void> _confirmSos(BuildContext context, Fix fix) async {
    final contact = store.trustedContact;
    if (contact.isEmpty) {
      showMessage(
        context,
        'Ajoutez d’abord un contact de confiance dans Réglages.',
      );
      return;
    }
    final confirmed = await _confirm(
      context,
      title: 'Envoyer un SOS ?',
      body:
          'Un SMS prêt à envoyer s’ouvrira pour $contact, avec la position. '
          'Il ne part que lorsque vous appuyez sur Envoyer.',
      action: 'Préparer le SMS',
    );
    if (!confirmed || !context.mounted) return;
    await store.raiseSos(tracker);
    if (!context.mounted) return;
    await openSms(context, contact, 'SOS. ${_shareText(fix)}');
  }

  Future<void> _confirmRemoval(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'Retirer ${tracker.name} ?',
      body: 'Ses trajets seront effacés de ce téléphone.',
      action: 'Retirer',
    );
    if (!confirmed) return;
    await store.removeTracker(tracker);
    onRemoved();
  }

  static Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}

class _Header extends StatelessWidget {
  const _Header({required this.tracker, required this.fix});

  final Tracker tracker;
  final Fix? fix;

  @override
  Widget build(BuildContext context) {
    final fix = this.fix;
    final now = DateTime.now();
    final status = TrackerStatus.of(fix, now);
    final scheme = Theme.of(context).colorScheme;
    final detail = switch (status) {
      TrackerStatus.waiting => 'En attente du premier signal',
      TrackerStatus.moving => 'En route · ${status.short(fix, now)}',
      TrackerStatus.stopped => 'En ligne · à l’arrêt',
      TrackerStatus.offline => 'Vu ${formatAge(fix!.time, now)}',
    };
    return Row(
      children: [
        TrackerAvatar(type: tracker.type, status: status, size: 60),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tracker.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              StatusPill(status: status, text: detail),
            ],
          ),
        ),
        if (fix != null) ...[
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatClock(fix.time),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'dernier signal',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) => store.isRecording
      ? FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.stop_rounded),
          label: const Text('Arrêter le suivi'),
          onPressed: store.stopRecording,
        )
      : FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: ToppColors.sun,
            foregroundColor: ToppColors.ink,
          ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Démarrer le suivi'),
          onPressed: () => startRecording(context, store),
        );
}

Future<void> startRecording(BuildContext context, AppStore store) async {
  final problem = await store.startRecording();
  if (problem == null || !context.mounted) return;
  showMessage(context, gpsProblemMessage(problem));
}

String gpsProblemMessage(GpsProblem problem) => switch (problem) {
  GpsProblem.serviceOff => 'Activez la localisation du téléphone.',
  GpsProblem.denied => 'Topp a besoin de votre accord pour lire le GPS.',
  GpsProblem.deniedForever =>
    'Autorisez la position dans Paramètres > Applications > Topp.',
};

class _FenceEditor extends StatefulWidget {
  const _FenceEditor({
    required this.store,
    required this.tracker,
    required this.fix,
  });

  final AppStore store;
  final Tracker tracker;
  final Fix fix;

  @override
  State<_FenceEditor> createState() => _FenceEditorState();
}

class _FenceEditorState extends State<_FenceEditor> {
  double? _dragging;

  Future<void> _save(double? radiusKm, {bool recenter = false}) {
    final current = widget.tracker.fence;
    final keep = current != null && !recenter;
    return widget.store.setFence(
      widget.tracker,
      radiusKm == null
          ? null
          : GeoFence(
              lat: keep ? current.lat : widget.fix.lat,
              lng: keep ? current.lng : widget.fix.lng,
              radiusKm: radiusKm,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fence = widget.tracker.fence;
    final radius = _dragging ?? fence?.radiusKm ?? 5.0;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: IconTile(
            icon: Icons.shield_outlined,
            color: fence == null ? null : scheme.online,
          ),
          title: const Text(
            'M’alerter s’il sort d’une zone',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          value: fence != null,
          onChanged: (on) => _save(on ? 5 : null),
        ),
        if (fence != null) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(child: Text('Rayon de la zone')),
              Text(
                '${radius.round()} km',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            min: 1,
            max: 60,
            divisions: 59,
            label: '${radius.round()} km',
            value: radius.clamp(1.0, 60.0),
            onChanged: (v) => setState(() => _dragging = v),
            onChangeEnd: (v) async {
              await _save(v.roundToDouble());
              if (mounted) setState(() => _dragging = null);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.my_location),
            label: const Text('Centrer sur sa position'),
            onPressed: () => _save(fence.radiusKm, recenter: true),
          ),
        ],
      ],
    );
  }
}

enum _ActionStyle { plain, primary, danger }

/// Grande tuile d'action, comme les raccourcis d'une course Yango.
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style = _ActionStyle.plain,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final _ActionStyle style;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (style) {
      _ActionStyle.plain => (scheme.surfaceContainerHighest, scheme.onSurface),
      _ActionStyle.primary => (scheme.onSurface, scheme.surface),
      _ActionStyle.danger => (
        scheme.error.withValues(alpha: 0.12),
        scheme.error,
      ),
    };
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(ToppRadius.card),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, color: foreground, size: 26),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.value,
    required this.unit,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String value;
  final String unit;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: OutlinedCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color ?? scheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  TextSpan(
                    text: unit.isEmpty ? '' : ' $unit',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.selectable = false,
  });

  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: selectable
                ? SelectableText(value, style: style)
                : Text(value, style: style),
          ),
        ],
      ),
    );
  }
}
