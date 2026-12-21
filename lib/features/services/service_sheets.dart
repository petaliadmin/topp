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

Future<void> showServiceSheet(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sheet,
    );

IconData assistanceIcon(Assistance kind) => switch (kind) {
  Assistance.tow => Icons.rv_hookup_rounded,
  Assistance.fuel => Icons.local_gas_station_rounded,
  Assistance.puncture => Icons.tire_repair_rounded,
  Assistance.battery => Icons.battery_alert_rounded,
  Assistance.mechanic => Icons.car_repair_rounded,
  Assistance.other => Icons.more_horiz_rounded,
};

IconData carServiceIcon(CarService service) => switch (service) {
  CarService.maintenance => Icons.oil_barrel_outlined,
  CarService.wash => Icons.local_car_wash_outlined,
  CarService.insurance => Icons.verified_user_outlined,
  CarService.inspection => Icons.fact_check_outlined,
  CarService.tires => Icons.album_outlined,
  CarService.parts => Icons.handyman_outlined,
};

String _vehicleLabel(Tracker? vehicle) => vehicle == null
    ? 'non précisé'
    : '${vehicle.name} (${vehicle.type.label})';

/// Mise en page commune : titre, texte, contenu, puis envoi. Le message
/// part sur WhatsApp : la personne le relit avant de l'envoyer.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.subtitle,
    required this.children,
    required this.message,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  /// Null tant qu'il manque une information.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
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
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            ...children,
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.send_rounded),
              label: const Text('Envoyer sur WhatsApp'),
              onPressed: text == null
                  ? null
                  : () => openWhatsApp(context, text, phone: servicePhone),
            ),
            if (servicePhone.isNotEmpty && text != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.sms_outlined),
                      label: const Text('SMS'),
                      onPressed: () => openSms(context, servicePhone, text),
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

/// Puces de choix d'un véhicule suivi, plus « Autre véhicule ».
class _VehicleChips extends StatelessWidget {
  const _VehicleChips({
    required this.vehicles,
    required this.selected,
    required this.onSelected,
  });

  final List<Tracker> vehicles;
  final Tracker? selected;
  final ValueChanged<Tracker?> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in vehicles)
          ChoiceChip(
            showCheckmark: false,
            avatar: Icon(v.type.icon, size: 18),
            label: Text(v.name),
            selected: selected == v,
            onSelected: (_) => onSelected(v),
          ),
        ChoiceChip(
          showCheckmark: false,
          label: const Text('Autre véhicule'),
          selected: selected == null,
          onSelected: (_) => onSelected(null),
        ),
      ],
    ),
  );
}

List<Tracker> _vehiclesOf(AppStore store) => [
  for (final t in store.trackers)
    if (canBeTowed(t.type)) t,
];

/// Dépannage : quel véhicule, où, et ce qu'il faut apporter.
class AssistanceSheet extends StatefulWidget {
  const AssistanceSheet({required this.store, required this.kind, super.key});

  final AppStore store;
  final Assistance kind;

  @override
  State<AssistanceSheet> createState() => _AssistanceSheetState();
}

class _AssistanceSheetState extends State<AssistanceSheet> {
  late final _vehicles = _vehiclesOf(widget.store);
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
    final fix = problem == null ? await currentFix() : null;
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (fix != null) {
        _place = _placeOf(fix);
        _placeIsMine = true;
      }
    });
    if (problem != null) {
      showMessage(context, gpsProblemMessage(problem));
    } else if (fix == null) {
      showMessage(context, 'Position introuvable : sortez à découvert.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final place = _place;
    return _Sheet(
      title: widget.kind.label,
      subtitle: widget.kind.need,
      message: assistanceMessage(
        kind: widget.kind,
        vehicle: _vehicleLabel(_vehicle),
        place: place,
        details: _details.text,
      ),
      children: [
        if (_vehicles.isNotEmpty)
          _VehicleChips(
            vehicles: _vehicles,
            selected: _vehicle,
            onSelected: (v) => setState(() => _choose(v)),
          ),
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
                    place == null
                        ? Icons.location_off_outlined
                        : Icons.place_rounded,
                    color: place == null ? scheme.error : scheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          capitalize(place?.description ?? 'lieu inconnu'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (place != null)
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
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Précisions (facultatif)',
            hintText: widget.kind.detailHint,
          ),
        ),
      ],
    );
  }
}

/// Entretien ou démarche : véhicule, ville, précisions.
class CarServiceSheet extends StatefulWidget {
  const CarServiceSheet({
    required this.store,
    required this.service,
    super.key,
  });

  final AppStore store;
  final CarService service;

  @override
  State<CarServiceSheet> createState() => _CarServiceSheetState();
}

class _CarServiceSheetState extends State<CarServiceSheet> {
  late final _vehicles = _vehiclesOf(widget.store);
  late Tracker? _vehicle = _vehicles.firstOrNull;
  final _city = TextEditingController();
  final _details = TextEditingController();

  @override
  void dispose() {
    _city.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: widget.service.label,
    subtitle: widget.service.pitch,
    message: _city.text.trim().isEmpty
        ? null
        : carServiceMessage(
            service: widget.service,
            vehicle: _vehicleLabel(_vehicle),
            city: _city.text,
            details: _details.text,
          ),
    children: [
      if (_vehicles.isNotEmpty)
        _VehicleChips(
          vehicles: _vehicles,
          selected: _vehicle,
          onSelected: (v) => setState(() => _vehicle = v),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _city,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Ville ou quartier',
          prefixIcon: Icon(Icons.place_outlined),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _details,
        maxLines: 2,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Précisions (facultatif)',
          hintText: widget.service.detailHint,
        ),
      ),
    ],
  );
}

/// Pose d'un boîtier par un technicien.
class InstallationSheet extends StatefulWidget {
  const InstallationSheet({super.key});

  @override
  State<InstallationSheet> createState() => _InstallationSheetState();
}

class _InstallationSheetState extends State<InstallationSheet> {
  static const _vehicles = [
    TrackerType.moto,
    TrackerType.car,
    TrackerType.truck,
    TrackerType.tractor,
  ];

  TrackerType _vehicle = TrackerType.moto;
  bool _hasDevice = false;
  final _city = TextEditingController();
  final _when = TextEditingController();

  @override
  void dispose() {
    _city.dispose();
    _when.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'Faire poser un boîtier',
    subtitle: 'Un technicien vient poser et cacher le traceur.',
    message: _city.text.trim().isEmpty
        ? null
        : installationMessage(
            vehicle: _vehicle,
            city: _city.text,
            when: _when.text,
            hasDevice: _hasDevice,
          ),
    children: [
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final type in _vehicles)
            ChoiceChip(
              showCheckmark: false,
              avatar: Icon(type.icon, size: 18),
              label: Text(type.label),
              selected: _vehicle == type,
              onSelected: (_) => setState(() => _vehicle = type),
            ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _city,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Ville ou quartier',
          prefixIcon: Icon(Icons.place_outlined),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _when,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Quand ? (facultatif)',
          hintText: 'Samedi matin',
          prefixIcon: Icon(Icons.event_outlined),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('J’ai déjà le boîtier'),
        value: _hasDevice,
        onChanged: (v) => setState(() => _hasDevice = v),
      ),
    ],
  );
}
