import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/gps_recorder.dart';
import '../../domain/geo.dart';
import '../../domain/phrases.dart';
import '../../domain/tracker.dart';
import 'tracker_list.dart';

class TrackerDetails extends StatelessWidget {
  const TrackerDetails({
    required this.store,
    required this.tracker,
    required this.track,
    required this.controller,
    required this.onRemoved,
    super.key,
  });

  final AppStore store;
  final Tracker tracker;
  final List<Fix> track;
  final ScrollController controller;
  final VoidCallback onRemoved;

  Fix? get _fix => store.lastFixes[tracker.id];

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        const SheetHandle(),
        _Header(tracker: tracker, fix: fix),
        if (tracker.isThisPhone) ...[
          const SizedBox(height: 16),
          _RecordButton(store: store),
        ],
        if (fix != null) ...[
          const SizedBox(height: 18),
          _buildActions(context, fix),
          const SizedBox(height: 18),
          _buildPlace(context, fix),
          const SizedBox(height: 16),
          _buildFacts(fix),
          if (track.length > 1) ..._buildTrack(),
          const SectionTitle('Sécurité'),
          _FenceEditor(store: store, tracker: tracker, fix: fix),
        ],
        const SectionTitle('Appareil'),
        Text('${tracker.protocol.label}, port ${tracker.protocol.port}'),
        SelectableText('Identifiant : ${tracker.identifier}'),
        const SizedBox(height: 8),
        if (!tracker.isOwner)
          const Text('Ce traceur est partagé avec vous en lecture seule.')
        else
          TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => _confirmRemoval(context),
          child: const Text('Retirer ce traceur'),
        ),
      ],
    );
  }

  Widget _buildActions(BuildContext context, Fix fix) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceAround,
    children: [
      _Action(
        icon: Icons.volume_up_outlined,
        label: 'Écouter',
        onPressed: () {
          final near = store.places.nearest(fix.lat, fix.lng);
          if (near != null) store.speak(positionPhrase(tracker, near));
        },
      ),
      _Action(
        icon: Icons.ios_share,
        label: 'WhatsApp',
        isPrimary: true,
        onPressed: () => openWhatsApp(context, _shareText(fix)),
      ),
      _Action(
        icon: Icons.sos,
        label: 'SOS',
        isDanger: true,
        onPressed: () => _confirmSos(context, fix),
      ),
    ],
  );

  String _shareText(Fix fix) =>
      '${tracker.name} est ${store.places.describe(fix.lat, fix.lng)} '
      '(vu à ${formatClock(fix.time)}).\n${mapLink(fix)}';

  Widget _buildPlace(BuildContext context, Fix fix) {
    final near = store.places.nearest(fix.lat, fix.lng);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.place, color: Theme.of(context).colorScheme.primary),
      title: Text(
        capitalize(store.places.describe(fix.lat, fix.lng)),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: near == null
          ? null
          : Text(positionPhrase(tracker, near).wolof),
    );
  }

  Widget _buildFacts(Fix fix) => SoftCard(
    child: Row(
      children: [
        _Fact(value: '${fix.speedKmh.round()} km/h', label: 'Vitesse'),
        _Fact(value: formatKm(trackLengthKm(track)), label: 'En 24 h'),
        _Fact(
          value: fix.battery == null ? '—' : '${fix.battery} %',
          label: 'Batterie',
        ),
      ],
    ),
  );

  List<Widget> _buildTrack() => [
    const SectionTitle('Trajet des dernières 24 h'),
    for (final (icon, fix) in [
      (Icons.trip_origin, track.first),
      (Icons.circle, track.last),
    ])
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(icon, size: 14, color: ToppColors.blue),
            const SizedBox(width: 12),
            Text(
              formatClock(fix.time),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(capitalize(store.places.describe(fix.lat, fix.lng))),
            ),
          ],
        ),
      ),
  ];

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
      body: store.isLocalOnly
          ? 'Ses trajets seront effacés de ce téléphone.'
          : 'Ses trajets seront effacés, pour vous et pour les personnes '
                'qui le suivent.',
      action: 'Retirer',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await store.removeTracker(tracker);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
      return;
    }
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
    final fresh = fix != null && now.difference(fix.time) <= staleAfter;
    final status = fix == null
        ? 'En attente du premier signal'
        : fresh
        ? 'En ligne'
        : 'Vu ${formatAge(fix.time, now)}';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tracker.name,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                status,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: fresh
                      ? Theme.of(context).colorScheme.online
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
        IconTile(icon: tracker.type.icon),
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
          ),
          icon: const Icon(Icons.stop),
          label: const Text('Arrêter le suivi'),
          onPressed: store.stopRecording,
        )
      : FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: const Text('Démarrer le suivi'),
          onPressed: () => startRecording(context, store),
        );
}

Future<void> startRecording(BuildContext context, AppStore store) async {
  final problem = await store.startRecording();
  if (problem == null || !context.mounted) return;
  showMessage(context, switch (problem) {
    GpsProblem.serviceOff => 'Activez la localisation du téléphone.',
    GpsProblem.denied => 'Topp a besoin de votre accord pour lire le GPS.',
    GpsProblem.deniedForever =>
      'Autorisez la position dans Paramètres > Applications > Topp.',
  });
}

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('M’alerter s’il sort d’une zone'),
          value: fence != null,
          onChanged: (on) => _save(on ? 5 : null),
        ),
        if (fence != null) ...[
          Text('Rayon de la zone : ${radius.round()} km'),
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

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
    this.isDanger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool isPrimary;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            fixedSize: const Size(56, 56),
            backgroundColor: isPrimary
                ? scheme.primary
                : scheme.surfaceContainerHighest,
            foregroundColor: isPrimary
                ? scheme.onPrimary
                : isDanger
                ? scheme.error
                : scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
}
