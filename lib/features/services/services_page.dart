import 'package:flutter/material.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/services.dart';
import '../../domain/tracker.dart';
import 'assistance_sheet.dart';
import 'car_service_sheet.dart';
import 'tontine_page.dart';

/// Dépannage, vente et pose de traceurs, tontine.
class ServicesPage extends StatelessWidget {
  const ServicesPage({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Services')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        _AssistanceCard(store: store),
        const SectionTitle('Acheter un traceur'),
        for (final offer in GpsOffer.values) ...[
          _OfferCard(offer: offer),
          const SizedBox(height: 10),
        ],
        const SectionTitle('Installation'),
        OutlinedCard(
          onTap: () => _showInstallation(context),
          child: const _Row(
            icon: Icons.build_circle_outlined,
            title: 'Faire poser un boîtier',
            body: 'Un technicien vient poser et cacher le traceur.',
            action: 'Demander',
          ),
        ),
        const SectionTitle('Entretien et démarches'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.45,
          children: [
            for (final service in CarService.values)
              OutlinedCard(
                padding: const EdgeInsets.all(14),
                onTap: () => showCarServiceSheet(context, store, service),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(
                      carServiceIcon(service),
                      color: Theme.of(context).colorScheme.primary,
                      size: 28,
                    ),
                    Text(
                      service.label,
                      maxLines: 2,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SectionTitle('Épargne'),
        OutlinedCard(
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const TontinePage())),
          child: const _Row(
            icon: Icons.savings_outlined,
            title: 'Tontine GPS',
            body: 'Un traceur pour chaque membre du groupe.',
            action: 'Calculer',
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Les demandes partent par WhatsApp : vous lisez le message '
          'avant de l’envoyer.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );

  void _showInstallation(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _InstallationSheet(),
  );
}

/// Grand bloc du dépannage : le besoin le plus urgent, en haut.
class _AssistanceCard extends StatelessWidget {
  const _AssistanceCard({required this.store});

  final AppStore store;

  static IconData iconOf(Assistance kind) => switch (kind) {
    Assistance.tow => Icons.rv_hookup_rounded,
    Assistance.fuel => Icons.local_gas_station_rounded,
    Assistance.puncture => Icons.tire_repair_rounded,
    Assistance.battery => Icons.battery_alert_rounded,
    Assistance.mechanic => Icons.car_repair_rounded,
    Assistance.other => Icons.more_horiz_rounded,
  };

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    decoration: BoxDecoration(
      color: ToppColors.ink,
      borderRadius: BorderRadius.circular(ToppRadius.card + 4),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: ToppColors.red,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'SOS dépannage',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'En panne sur la route ?',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Envoyez votre position au dépanneur.',
          style: TextStyle(color: Color(0xFFB9BDC4)),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.05,
          children: [
            for (final kind in Assistance.values)
              Material(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(ToppRadius.control),
                child: InkWell(
                  borderRadius: BorderRadius.circular(ToppRadius.control),
                  onTap: () => showAssistanceSheet(context, store, kind),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(iconOf(kind), color: ToppColors.sun, size: 30),
                      const SizedBox(height: 8),
                      FittedBox(
                        child: Text(
                          kind.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer});

  final GpsOffer offer;

  @override
  Widget build(BuildContext context) => OutlinedCard(
    onTap: () =>
        openWhatsApp(context, quoteMessage(offer), phone: servicePhone),
    child: _Row(
      icon: offer.type.icon,
      title: offer.label,
      body: offer.pitch,
      action: 'Prix',
    ),
  );
}

/// Icône, titre, texte court et action, sur une ligne de carte.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final String action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        IconTile(icon: icon, color: scheme.primary),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.3),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          action,
          style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _InstallationSheet extends StatefulWidget {
  const _InstallationSheet();

  @override
  State<_InstallationSheet> createState() => _InstallationSheetState();
}

class _InstallationSheetState extends State<_InstallationSheet> {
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
  Widget build(BuildContext context) => Padding(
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
          Text(
            'Faire poser un boîtier',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in _vehicles)
                ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(
                    type.icon,
                    size: 18,
                    color: _vehicle == type ? selectedChipColor(context) : null,
                  ),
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
            decoration: const InputDecoration(
              labelText: 'Ville ou quartier',
              prefixIcon: Icon(Icons.place_outlined),
            ),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            controller: _when,
            decoration: const InputDecoration(
              labelText: 'Quand ? (facultatif)',
              hintText: 'Samedi matin',
              prefixIcon: Icon(Icons.event_outlined),
            ),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('J’ai déjà le boîtier'),
            value: _hasDevice,
            onChanged: (v) => setState(() => _hasDevice = v),
          ),
          const SizedBox(height: 8),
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
                    installationMessage(
                      vehicle: _vehicle,
                      city: _city.text,
                      when: _when.text,
                      hasDevice: _hasDevice,
                    ),
                    phone: servicePhone,
                  ),
          ),
        ],
      ),
    ),
  );
}
