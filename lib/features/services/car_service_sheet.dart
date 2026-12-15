import 'package:flutter/material.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/services.dart';
import '../../domain/tracker.dart';

IconData carServiceIcon(CarService service) => switch (service) {
  CarService.maintenance => Icons.oil_barrel_outlined,
  CarService.wash => Icons.local_car_wash_outlined,
  CarService.insurance => Icons.verified_user_outlined,
  CarService.inspection => Icons.fact_check_outlined,
  CarService.tires => Icons.album_outlined,
  CarService.parts => Icons.handyman_outlined,
};

Future<void> showCarServiceSheet(
  BuildContext context,
  AppStore store,
  CarService service,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => CarServiceSheet(store: store, service: service),
);

/// Demande d'entretien ou de démarche : véhicule, ville, précisions.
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
  late final List<Tracker> _vehicles = [
    for (final t in widget.store.trackers)
      if (canBeTowed(t.type)) t,
  ];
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
  Widget build(BuildContext context) {
    final service = widget.service;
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
            Text(service.label, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              service.pitch,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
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
                      onSelected: (_) => setState(() => _vehicle = v),
                    ),
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Autre véhicule'),
                    selected: _vehicle == null,
                    onSelected: (_) => setState(() => _vehicle = null),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _city,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Ville ou quartier',
                prefixIcon: Icon(Icons.place_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _details,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Précisions (facultatif)',
                hintText: service.detailHint,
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
              onPressed: _city.text.trim().isEmpty
                  ? null
                  : () => openWhatsApp(
                      context,
                      carServiceMessage(
                        service: service,
                        vehicle: _vehicle == null
                            ? 'non précisé'
                            : '${_vehicle!.name} (${_vehicle!.type.label})',
                        city: _city.text,
                        details: _details.text,
                      ),
                      phone: servicePhone,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
