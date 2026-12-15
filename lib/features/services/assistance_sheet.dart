import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/gps_recorder.dart';
import '../../domain/services.dart';
import '../../domain/tracker.dart';
import '../map/tracker_details.dart' show gpsProblemMessage;

Future<void> showAssistanceSheet(
  BuildContext context,
  AppStore store,
  Assistance kind,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => AssistanceSheet(store: store, kind: kind),
);

/// Demande de dépannage : quel véhicule, où, et ce qu'il faut apporter.
class AssistanceSheet extends StatefulWidget {
  const AssistanceSheet({required this.store, required this.kind, super.key});

  final AppStore store;
  final Assistance kind;

  @override
  State<AssistanceSheet> createState() => _AssistanceSheetState();
}

class _AssistanceSheetState extends State<AssistanceSheet> {
  late final List<Tracker> _vehicles = [
    for (final t in widget.store.trackers)
      if (canBeTowed(t.type)) t,
  ];
  Tracker? _vehicle;
  HelpPlace? _place;
  bool _placeIsMine = false;
  bool _locating = false;
  final _details = TextEditingController();

  @override
  void initState() {
    super.initState();
    _choose(_vehicles.firstOrNull);
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  HelpPlace _placeOf(Fix fix) => HelpPlace(
    description: widget.store.places.describe(fix.lat, fix.lng),
    fix: fix,
  );

  /// Par défaut, l'aide va là où le traceur du véhicule l'a vu en dernier.
  void _choose(Tracker? vehicle) {
    _vehicle = vehicle;
    if (_placeIsMine) return;
    final fix = vehicle == null ? null : widget.store.lastFixes[vehicle.id];
    _place = fix == null ? null : _placeOf(fix);
  }

  Future<void> _useMyPosition() async {
    setState(() => _locating = true);
    final problem = await ensureLocationAccess();
    if (problem != null) {
      if (mounted) {
        setState(() => _locating = false);
        showMessage(context, gpsProblemMessage(problem));
      }
      return;
    }
    await for (final fix in currentPosition()) {
      if (!mounted) return;
      setState(() {
        _place = _placeOf(fix);
        _placeIsMine = true;
      });
    }
    if (mounted) setState(() => _locating = false);
  }

  String get _message => assistanceMessage(
    kind: widget.kind,
    vehicle: _vehicle == null
        ? 'non précisé'
        : '${_vehicle!.name} (${_vehicle!.type.label})',
    place: _place,
    details: _details.text,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kind = widget.kind;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(kind.label, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(kind.need, style: TextStyle(color: scheme.onSurfaceVariant)),
            if (_vehicles.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in _vehicles)
                    ChoiceChip(
                      showCheckmark: false,
                      avatar: Icon(
                        v.type.icon,
                        size: 18,
                        color: _vehicle == v
                            ? selectedChipColor(context)
                            : null,
                      ),
                      label: Text(v.name),
                      selected: _vehicle == v,
                      onSelected: (_) => setState(() => _choose(v)),
                    ),
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Autre véhicule'),
                    selected: _vehicle == null,
                    onSelected: (_) => setState(() => _choose(null)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SoftCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _place == null
                            ? Icons.location_off_outlined
                            : Icons.place_rounded,
                        color: _place == null ? scheme.error : scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              capitalize(_place?.description ?? 'lieu inconnu'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_place case final place?)
                              Text(
                                _placeIsMine
                                    ? 'Ma position'
                                    : 'Signal du véhicule à '
                                          '${formatClock(place.fix.time)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 24),
                    child: TextButton.icon(
                      onPressed: _locating ? null : _useMyPosition,
                      icon: _locating
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_rounded, size: 18),
                      label: const Text('Utiliser ma position'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _details,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Précisions (facultatif)',
                hintText: kind.detailHint,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ToppColors.sun,
                foregroundColor: ToppColors.ink,
              ),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Envoyer sur WhatsApp'),
              onPressed: () =>
                  openWhatsApp(context, _message, phone: servicePhone),
            ),
            if (servicePhone.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.sms_outlined),
                      label: const Text('SMS'),
                      onPressed: () => openSms(context, servicePhone, _message),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.call_outlined),
                      label: const Text('Appeler'),
                      onPressed: () => openDialer(context, servicePhone),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
