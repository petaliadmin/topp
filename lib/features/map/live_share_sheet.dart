import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/tracker.dart';

/// Durées proposées pour un suivi en direct.
const liveShareDurations = [
  (Duration(minutes: 30), '30 min'),
  (Duration(hours: 1), '1 heure'),
  (Duration(hours: 4), '4 heures'),
  (Duration(days: 1), '1 jour'),
];

String liveShareMessage(Tracker tracker, ShareLink link) =>
    'Suivez ${tracker.name} en direct jusqu’à '
    '${formatClock(link.expiresAt)} : ${link.url}\n'
    'Le lien s’ouvre dans le navigateur, sans rien installer.';

/// Partage par WhatsApp : la position du moment, ou un lien qui suit le
/// traceur en direct pendant une durée choisie.
Future<void> showLiveShareSheet(
  BuildContext context, {
  required AppStore store,
  required Tracker tracker,
  required String snapshotText,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _LiveShareSheet(
    store: store,
    tracker: tracker,
    snapshotText: snapshotText,
  ),
);

class _LiveShareSheet extends StatefulWidget {
  const _LiveShareSheet({
    required this.store,
    required this.tracker,
    required this.snapshotText,
  });

  final AppStore store;
  final Tracker tracker;
  final String snapshotText;

  @override
  State<_LiveShareSheet> createState() => _LiveShareSheetState();
}

class _LiveShareSheetState extends State<_LiveShareSheet> {
  List<ShareLink>? _links;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final links = await widget.store.shareLinks(widget.tracker);
      if (mounted) setState(() => _links = links);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _create(Duration duration) async {
    setState(() => _busy = true);
    try {
      final link = await widget.store.createShareLink(widget.tracker, duration);
      if (!mounted) return;
      setState(() => _links = [...?_links, link]);
      await openWhatsApp(context, liveShareMessage(widget.tracker, link));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(ShareLink link) async {
    try {
      await widget.store.revokeShareLink(widget.tracker, link);
      if (mounted) {
        setState(() => _links = _links?.where((l) => l.id != link.id).toList());
        showMessage(context, 'Lien arrêté : il ne montre plus rien.');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final links = _links;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Partager ${widget.tracker.name}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Le lien suit le traceur en direct, puis s’arrête tout seul. '
              'Vous pouvez aussi l’arrêter à tout moment.',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (duration, label) in liveShareDurations)
                  ActionChip(
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(label),
                    onPressed: _busy ? null : () => _create(duration),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              icon: const Icon(Icons.place_outlined),
              label: const Text('Envoyer seulement la position actuelle'),
              onPressed: () => openWhatsApp(context, widget.snapshotText),
            ),
            if (_error case final error?)
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (links != null && links.isNotEmpty) ...[
              const SectionTitle('Liens actifs'),
              for (final link in links)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link),
                  title: Text('Jusqu’à ${formatClock(link.expiresAt)}'),
                  trailing: TextButton(
                    onPressed: () => _revoke(link),
                    child: const Text('Arrêter'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
