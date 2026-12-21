import 'package:flutter/material.dart';

import '../../core/clock.dart';
import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/topp_icons.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../data/gps_recorder.dart';
import '../../domain/app_domain.dart';
import '../../domain/geo.dart';
import '../../domain/phrases.dart';
import '../../domain/protocol.dart';
import '../../domain/theft.dart';
import '../../domain/tracker.dart';
import '../../domain/zone.dart';
import '../add/device_setup_page.dart';
import '../reliability/reliability_card.dart';
import '../services/landmarks_page.dart';
import 'live_share_sheet.dart';
import 'today_card.dart';
import 'tracker_list.dart';
import 'zone_editor_page.dart';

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
          const SectionTitle('Fiabilité du suivi'),
          ReliabilityCard(store: store),
        ],
        if (fix != null) ...[
          const SizedBox(height: 18),
          _buildActions(context, fix),
          const SizedBox(height: 18),
          _buildPlace(context, fix),
          const SizedBox(height: 16),
          _buildFacts(fix),
          if (track.length > 1) ..._buildTrack(context),
          if (store.hasZones(tracker) || track.length > 1)
            TodayCard(store: store, tracker: tracker, track: track),
          if (tracker.type == TrackerType.person)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Suivi avec l’accord de cette personne. Elle voit qu’elle est '
                'suivie et peut arrêter depuis son téléphone.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          const SectionTitle('Sécurité'),
          if (store.isLocalOnly || tracker.isOwner)
            _FenceEditor(store: store, tracker: tracker, fix: fix)
          else
            Text(
              tracker.fence == null
                  ? 'Aucune zone d’alerte.'
                  : 'Zone d’alerte de ${formatRadius(tracker.fence!.radiusKm)}, '
                        'placée par son propriétaire.',
            ),
        ],
        if (tracker.isOwner && store.canShareLive(tracker))
          _ReturnTime(store: store, tracker: tracker),
        if (store.hasZones(tracker)) _Zones(store: store, tracker: tracker),
        if (store.hasZones(tracker))
          _NightWatchTile(store: store, tracker: tracker),
        if (store.hasZones(tracker))
          _TheftWatchTile(store: store, tracker: tracker),
        if (store.hasZones(tracker))
          _HealthWatchTile(store: store, tracker: tracker),
        if (tracker.stolen || store.canShareLive(tracker))
          _TheftSection(store: store, tracker: tracker),
        const SectionTitle('Appareil'),
        Text('${tracker.protocol.label}, port ${tracker.protocol.port}'),
        SelectableText('Identifiant : ${tracker.identifier}'),
        if (tracker.isOwner && !tracker.isThisPhone &&
            tracker.protocol != LinkProtocol.phone)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.sms_outlined),
              label: const Text('Régler le boîtier par SMS'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      DeviceSetupPage(store: store, tracker: tracker),
                ),
              ),
            ),
          ),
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
        onPressed: () => store.canShareLive(tracker)
            ? showLiveShareSheet(
                context,
                store: store,
                tracker: tracker,
                snapshotText: _shareText(fix),
              )
            : openWhatsApp(context, _shareText(fix)),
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
      trailing: IconButton(
        tooltip: 'Enregistrer ce lieu comme repère',
        icon: const Icon(Icons.bookmark_add_outlined),
        onPressed: () => askLandmarkName(context, store, fix.lat, fix.lng),
      ),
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

  List<Widget> _buildTrack(BuildContext context) => [
    const SectionTitle('Trajet des dernières 24 h'),
    for (final (icon, fix) in [
      (Icons.trip_origin, track.first),
      (Icons.circle, track.last),
    ])
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: Theme.of(context).colorScheme.primary,
            ),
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

  /// Avec un compte, le SOS prévient tous ceux qui suivent ce traceur ;
  /// le SMS au contact de confiance s'ajoute, et prend le relais sans
  /// internet.
  Future<void> _confirmSos(BuildContext context, Fix fix) async {
    final contact = store.trustedContact;
    final online =
        store.canShareLive(tracker) ||
        (!tracker.isOwner && !store.isLocalOnly);
    if (contact.isEmpty && !online) {
      showMessage(
        context,
        'Ajoutez d’abord un contact de confiance dans Réglages.',
      );
      return;
    }
    final confirmed = await _confirm(
      context,
      title: 'Envoyer un SOS ?',
      body: [
        if (online)
          'Toutes les personnes qui suivent ${tracker.name} seront alertées.',
        if (contact.isNotEmpty)
          'Un SMS prêt à envoyer s’ouvrira pour $contact, avec la position. '
              'Il ne part que lorsque vous appuyez sur Envoyer.',
      ].join('\n\n'),
      action: 'Envoyer le SOS',
    );
    if (!confirmed || !context.mounted) return;
    final reached = await store.raiseSos(tracker);
    if (!context.mounted) return;
    if (online && !reached) {
      showMessage(context, 'Pas d’internet : le SOS n’a pas pu partir en ligne.');
    }
    if (contact.isNotEmpty) {
      await openSms(context, contact, 'SOS. ${_shareText(fix)}');
    }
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
                      : Theme.of(context).colorScheme.warning,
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

  Future<void> _save(double? radiusKm, {bool recenter = false}) async {
    final current = widget.tracker.fence;
    final keep = current != null && !recenter;
    try {
      await _apply(radiusKm, current: current, keep: keep);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _apply(
    double? radiusKm, {
    required GeoFence? current,
    required bool keep,
  }) {
    return widget.store.setFence(
      widget.tracker,
      radiusKm == null
          ? null
          : GeoFence(
              lat: keep ? current!.lat : widget.fix.lat,
              lng: keep ? current!.lng : widget.fix.lng,
              radiusKm: radiusKm,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fence = widget.tracker.fence;
    final radius = _dragging ?? fence?.radiusKm ?? defaultFenceKm;
    final step = nearestFenceStep(radius);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('M’alerter s’il sort d’une zone'),
          subtitle: const Text(
            'La zone est un cercle autour de sa position actuelle.',
          ),
          value: fence != null,
          onChanged: (on) => _save(on ? defaultFenceKm : null),
        ),
        if (fence != null) ...[
          Text('Rayon de la zone : ${formatRadius(radius)}'),
          Slider(
            max: (fenceStepsKm.length - 1).toDouble(),
            divisions: fenceStepsKm.length - 1,
            label: formatRadius(fenceStepsKm[step]),
            value: step.toDouble(),
            onChanged: (v) =>
                setState(() => _dragging = fenceStepsKm[v.round()]),
            onChangeEnd: (v) async {
              await _save(fenceStepsKm[v.round()]);
              if (mounted) setState(() => _dragging = null);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.my_location),
            label: const Text('Recentrer sur sa position actuelle'),
            onPressed: () => _save(fence.radiusKm, recenter: true),
          ),
        ],
      ],
    );
  }
}

/// Rayons proposés : de la maison ou du champ (100 m) à la région (60 km).
const fenceStepsKm = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 40.0, 60.0];
const defaultFenceKm = 1.0;

int nearestFenceStep(double km) {
  var best = 0;
  for (var i = 1; i < fenceStepsKm.length; i++) {
    if ((fenceStepsKm[i] - km).abs() < (fenceStepsKm[best] - km).abs()) {
      best = i;
    }
  }
  return best;
}

String formatRadius(double km) =>
    km < 1 ? '${(km * 1000).round()} m' : '${km.round()} km';

/// Zones dessinées : pâturages, champs interdits… surveillées par le
/// serveur, une alerte à la sortie ou à l'entrée.
class _Zones extends StatelessWidget {
  const _Zones({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  Future<void> _edit(BuildContext context, [Zone? zone]) => Navigator.of(
    context,
  ).push(
    MaterialPageRoute<bool>(
      builder: (_) =>
          ZoneEditorPage(store: store, tracker: tracker, zone: zone),
    ),
  );

  Future<void> _delete(BuildContext context, Zone zone) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${zone.name ?? 'la zone'} » ?'),
        content: const Text('Il n’y aura plus d’alerte pour cette zone.'),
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
    try {
      await store.deleteZone(tracker, zone);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editable = store.canEditZones(tracker);
    final zones = [for (final z in tracker.zones) if (!z.isPrimary) z];
    final domain = store.activeDomain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Zones'),
        if (zones.isEmpty)
          Text(
            editable
                ? 'Dessinez le ${domain.allowedZone.toLowerCase()} pour être '
                      'prévenu s’il en sort, ou un lieu interdit pour être '
                      'prévenu s’il y entre.'
                : 'Aucune zone dessinée.',
          ),
        for (final zone in zones)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              zone.kind == ZoneKind.allowed ? ToppIcons.zone : Icons.block_rounded,
              color: zone.kind == ZoneKind.allowed
                  ? scheme.primary
                  : scheme.error,
            ),
            title: Text(zone.name ?? 'Zone'),
            subtitle: Text(
              [
                zone.kind == ZoneKind.allowed
                    ? 'Alerte à la sortie'
                    : 'Alerte à l’entrée',
                if (zone.isScheduled)
                  formatRange(zone.activeFrom!, zone.activeUntil!),
                if (zone.isViolated)
                  zone.kind == ZoneKind.allowed
                      ? 'dehors en ce moment'
                      : 'dedans en ce moment',
              ].join(' · '),
            ),
            onTap: editable ? () => _edit(context, zone) : null,
            trailing: editable
                ? IconButton(
                    tooltip: 'Supprimer ${zone.name ?? 'la zone'}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(context, zone),
                  )
                : null,
          ),
        if (editable) ...[
          const SizedBox(height: 4),
          OutlinedButton.icon(
            icon: const Icon(Icons.draw_outlined),
            label: const Text('Dessiner une zone'),
            onPressed: () => _edit(context),
          ),
        ],
      ],
    );
  }
}

/// Surveillance de nuit : un animal qui s'éloigne de son point de repos
/// en pleine nuit est le premier signe d'un vol.
class _NightWatchTile extends StatelessWidget {
  const _NightWatchTile({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final watch = tracker.nightWatch;
    final editable = store.canEditZones(tracker);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.nightlight_outlined),
      title: const Text('Surveillance de nuit'),
      subtitle: Text(
        watch == null
            ? 'Alerte si ${tracker.name} bouge la nuit.'
            : '${formatRange(watch.from, watch.until)} · alerte au-delà '
                  'de ${formatMeters(watch.distanceM)}',
      ),
      trailing: editable
          ? Text(watch == null ? 'Activer' : 'Régler')
          : null,
      onTap: editable
          ? () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (_) => _NightWatchSheet(store: store, tracker: tracker),
            )
          : null,
    );
  }
}

/// Santé : un animal immobile des heures en pleine journée est peut-être
/// malade, blessé ou mort.
class _HealthWatchTile extends StatelessWidget {
  const _HealthWatchTile({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  static const _choices = [120, 180, 240, 360];

  Future<void> _pick(BuildContext context) async {
    final current = tracker.stillMinutes;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                'Immobile en journée',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Entre 7 h et 19 h, alerte s’il ne bouge pas de plus de 50 m '
                'pendant :',
              ),
            ),
            for (final minutes in _choices)
              ListTile(
                title: Text(formatMinutes(minutes)),
                trailing: current == minutes ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, minutes),
              ),
            ListTile(
              title: const Text('Désactivée'),
              trailing: current == null ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, 0),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    try {
      await store.setHealthWatch(tracker, picked == 0 ? null : picked);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final minutes = tracker.stillMinutes;
    final editable = store.canEditZones(tracker);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.healing_outlined),
      title: const Text('Immobile en journée'),
      subtitle: Text(
        minutes == null
            ? 'Désactivée'
            : 'Alerte après ${formatMinutes(minutes)} sans bouger, de 7 h à 19 h',
      ),
      trailing: editable ? Text(minutes == null ? 'Activer' : 'Régler') : null,
      onTap: editable ? () => _pick(context) : null,
    );
  }
}

/// Déclaration de vol : dossier pour la gendarmerie, alerte aux voisins,
/// puis « retrouvé ».
class _TheftSection extends StatelessWidget {
  const _TheftSection({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  Future<void> _document(BuildContext context, TheftReport report) async {
    try {
      final url = await store.theftDocumentUrl(tracker, report);
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Dossier pour la gendarmerie',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Faits, dernière position sûre, trajet, alertes et relevé '
                  'horodaté des positions, en PDF. Le lien reste valable 30 '
                  'jours.',
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Envoyer par WhatsApp'),
                  onPressed: () => openWhatsApp(
                    context,
                    'Dossier de vol de ${tracker.name} (Topp) : $url',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Ouvrir le dossier'),
                  onPressed: () => openWeb(context, url),
                ),
              ],
            ),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  Future<void> _found(BuildContext context, TheftReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${tracker.name} est retrouvé ?'),
        content: const Text(
          'Les éleveurs prévenus verront qu’il est retrouvé. Le dossier '
          'reste disponible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Pas encore'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Oui, retrouvé'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !context.mounted) return;
    try {
      await store.markFound(tracker, report);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = store.openReportFor(tracker);
    final scheme = Theme.of(context).colorScheme;
    if (report == null) {
      if (tracker.stolen) {
        return const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Déclaré volé. Synchronisation en cours…'),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: OutlinedButton.icon(
          icon: Icon(Icons.report_outlined, color: scheme.error),
          label: const Text('Déclarer un vol'),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => _ReportTheftSheet(store: store, tracker: tracker),
          ),
        ),
      );
    }
    final owner = tracker.isOwner;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Déclaré volé',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: scheme.onErrorContainer,
                ),
              ),
              Text(
                'En sécurité jusqu’à ${formatClock(report.since)}, '
                '${formatAge(report.since, DateTime.now())}.'
                '${report.sharedWithCommunity ? ' Les éleveurs voisins sont prévenus.' : ''}',
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              if (owner) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Dossier pour la gendarmerie'),
                  onPressed: () => _document(context, report),
                ),
                TextButton(
                  onPressed: () => _found(context, report),
                  child: const Text('Il est retrouvé'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportTheftSheet extends StatefulWidget {
  const _ReportTheftSheet({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  State<_ReportTheftSheet> createState() => _ReportTheftSheetState();
}

class _ReportTheftSheetState extends State<_ReportTheftSheet> {
  final _note = TextEditingController();
  late bool _share = widget.store.activeDomain == AppDomain.elevage;

  /// Nul : le serveur choisit juste avant la première alerte suspecte.
  DateTime? _since;
  bool _saving = false;

  Future<void> _pickSince() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      helpText: 'Dernier jour où il était en sécurité',
      firstDate: now.subtract(const Duration(days: 29)),
      lastDate: now,
      initialDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: 'Dernière heure sûre',
      initialTime: TimeOfDay.fromDateTime(now.subtract(const Duration(hours: 3))),
    );
    if (time == null) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    setState(() => _since = at.isAfter(now) ? now : at);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.store.reportTheft(
        widget.tracker,
        shareCommunity: _share,
        since: _since,
        note: _note.text,
      );
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Déclarer le vol de ${widget.tracker.name}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Topp prépare un dossier pour la gendarmerie. Prévenez-la aussi '
              'au plus vite : le 17, ou la brigade la plus proche.',
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('En sécurité jusqu’à'),
              subtitle: Text(
                _since == null
                    ? 'Juste avant la première alerte suspecte'
                    : '${formatAge(_since!.toUtc(), DateTime.now())}, '
                          '${formatClock(_since!.toUtc())}',
              ),
              trailing: const Text('Changer'),
              onTap: _pickSince,
            ),
            TextField(
              controller: _note,
              maxLength: 500,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Ce que vous avez constaté',
                hintText: 'Parc ouvert, traces de camion…',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Prévenir les éleveurs voisins'),
              subtitle: const Text(
                'Ceux qui sont inscrits voient la zone (à 1 km près), '
                'l’espèce et la direction. Jamais votre nom ni votre numéro.',
              ),
              value: _share,
              onChanged: (v) => setState(() => _share = v),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: _saving ? null : _save,
              child: const Text('Déclarer le vol'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Protection contre le vol : vitesse de véhicule, collier muet, batterie.
class _TheftWatchTile extends StatelessWidget {
  const _TheftWatchTile({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final watch = tracker.theftWatch;
    final editable = store.canEditZones(tracker);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.shield_outlined),
      title: const Text('Protection contre le vol'),
      subtitle: Text(
        watch == null ? 'Désactivée' : describeTheftWatch(watch),
      ),
      trailing: editable ? Text(watch == null ? 'Activer' : 'Régler') : null,
      onTap: editable
          ? () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (_) => _TheftWatchSheet(store: store, tracker: tracker),
            )
          : null,
    );
  }
}

String formatMinutes(int minutes) => minutes < 60
    ? '$minutes min'
    : minutes % 60 == 0
    ? '${minutes ~/ 60} h'
    : '${minutes ~/ 60} h ${minutes % 60}';

String describeTheftWatch(TheftWatch watch) => [
  if (watch.speedLimitKmh case final speed?) 'plus de $speed km/h',
  if (watch.silenceMinutes case final minutes?)
    'muet ${formatMinutes(minutes)}',
  if (watch.batteryMinPct case final pct?) 'batterie $pct %',
].join(' · ');

class _TheftWatchSheet extends StatefulWidget {
  const _TheftWatchSheet({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  State<_TheftWatchSheet> createState() => _TheftWatchSheetState();
}

class _TheftWatchSheetState extends State<_TheftWatchSheet> {
  static const _speeds = [8, 12, 20, 40, 80];
  static const _silences = [60, 120, 240, 480, 1440];
  static const _batteries = [10, 20, 30];

  late final TheftWatch _suggested = TheftWatch.suggestedFor(
    widget.tracker.type,
  );
  late TheftWatch _watch = widget.tracker.theftWatch ?? _suggested;
  bool _saving = false;

  Future<void> _save(TheftWatch watch) async {
    setState(() => _saving = true);
    try {
      await widget.store.setTheftWatch(widget.tracker, watch);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _row({
    required String title,
    required String help,
    required int? value,
    required List<int> choices,
    required String Function(int) label,
    required int fallback,
    required void Function(int?) onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(help),
        value: value != null,
        onChanged: (on) => onChanged(on ? fallback : null),
      ),
      if (value != null)
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final choice in choices)
              ChoiceChip(
                label: Text(label(choice)),
                selected: value == choice,
                onSelected: (_) => onChanged(choice),
              ),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Protection contre le vol',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Chaque alerte part une seule fois, puis se réarme quand tout '
            'redevient normal.',
          ),
          _row(
            title: 'Vitesse de véhicule',
            help: 'Un animal qui va plus vite est dans un camion.',
            value: _watch.speedLimitKmh,
            choices: _speeds,
            label: (v) => '$v km/h',
            fallback: 12,
            onChanged: (v) =>
                setState(() => _watch = _watch.copyWith(speedLimitKmh: () => v)),
          ),
          _row(
            title: 'Collier muet',
            help: 'Plus de position : collier arraché, cassé ou vide.',
            value: _watch.silenceMinutes,
            choices: _silences,
            label: formatMinutes,
            fallback: 240,
            onChanged: (v) => setState(
              () => _watch = _watch.copyWith(silenceMinutes: () => v),
            ),
          ),
          _row(
            title: 'Batterie faible',
            help: 'Pour recharger avant la coupure.',
            value: _watch.batteryMinPct,
            choices: _batteries,
            label: (v) => '$v %',
            fallback: 20,
            onChanged: (v) => setState(
              () => _watch = _watch.copyWith(batteryMinPct: () => v),
            ),
          ),
          const SizedBox(height: 14),
          if (_watch != _suggested)
            TextButton(
              onPressed: () => setState(() => _watch = _suggested),
              child: const Text('Réglages conseillés'),
            ),
          FilledButton(
            onPressed: _saving ? null : () => _save(_watch),
            child: Text(_watch.isEmpty ? 'Tout désactiver' : 'Enregistrer'),
          ),
        ],
      ),
    ),
  );
}

String formatMeters(int meters) =>
    meters < 1000 ? '$meters m' : '${(meters / 1000).toStringAsFixed(meters % 1000 == 0 ? 0 : 1)} km';

class _NightWatchSheet extends StatefulWidget {
  const _NightWatchSheet({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  State<_NightWatchSheet> createState() => _NightWatchSheetState();
}

class _NightWatchSheetState extends State<_NightWatchSheet> {
  static const _distances = [100, 300, 500, 1000];

  late NightWatch _watch = widget.tracker.nightWatch ?? NightWatch.standard;
  bool _saving = false;

  Future<void> _save(NightWatch? watch) async {
    setState(() => _saving = true);
    try {
      await widget.store.setNightWatch(widget.tracker, watch);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Surveillance de nuit',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Topp retient où il se repose au début de la nuit, ou à son '
            'entrée dans l’enclos. S’il s’en éloigne, tous ceux qui le '
            'suivent sont alertés, une fois par nuit.',
          ),
          const SizedBox(height: 8),
          HourRange(
            from: _watch.from,
            until: _watch.until,
            onChanged: (from, until) => setState(
              () => _watch = NightWatch(
                from: from,
                until: until,
                distanceM: _watch.distanceM,
              ),
            ),
          ),
          const Text('Alerte s’il s’éloigne de plus de'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final meters in _distances)
                ChoiceChip(
                  label: Text(formatMeters(meters)),
                  selected: _watch.distanceM == meters,
                  onSelected: (_) => setState(
                    () => _watch = NightWatch(
                      from: _watch.from,
                      until: _watch.until,
                      distanceM: meters,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _saving || _watch.from == _watch.until
                ? null
                : () => _save(_watch),
            child: const Text('Enregistrer'),
          ),
          if (widget.tracker.nightWatch != null)
            TextButton(
              onPressed: _saving ? null : () => _save(null),
              child: const Text('Arrêter la surveillance'),
            ),
        ],
      ),
    ),
  );
}

/// Heure de retour prévue : passé ce délai hors de sa zone, tous ceux qui
/// suivent le traceur sont prévenus, même si le téléphone est hors réseau.
class _ReturnTime extends StatelessWidget {
  const _ReturnTime({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      helpText: 'Heure de retour prévue',
      initialTime: TimeOfDay.fromDateTime(
        tracker.returnBy?.toLocal() ?? now.add(const Duration(hours: 6)),
      ),
    );
    if (picked == null || !context.mounted) return;
    var at = DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    // Une heure déjà passée aujourd'hui veut dire demain : sortie de nuit.
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    await _save(context, at);
  }

  Future<void> _save(BuildContext context, DateTime? at) async {
    try {
      await store.setReturnBy(tracker, at);
    } on ApiException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final returnBy = tracker.returnBy;
    final pending = returnBy != null && returnBy.isAfter(DateTime.now());
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(ToppIcons.pirogue),
      title: Text(
        pending
            ? 'Retour prévu à ${formatClock(returnBy)}'
            : 'Prévenir s’il ne rentre pas à l’heure',
      ),
      subtitle: Text(
        tracker.fence == null
            ? 'Sans zone d’alerte, tous ceux qui le suivent seront prévenus '
                  'à l’heure dite.'
            : 'Sans retour dans la zone à l’heure dite, tous ceux qui le '
                  'suivent sont alertés.',
      ),
      trailing: pending
          ? IconButton(
              tooltip: 'Annuler l’heure de retour',
              icon: const Icon(Icons.close),
              onPressed: () => _save(context, null),
            )
          : const Icon(Icons.chevron_right),
      onTap: () => _pick(context),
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
