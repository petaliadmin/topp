import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/tontine.dart';

class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key});

  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  int _members = 8;
  int _daily = 500;
  int _price = 35000;

  @override
  Widget build(BuildContext context) {
    final tontine = Tontine(
      members: _members,
      dailyContribution: _daily,
      trackerPrice: _price,
    );
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Tontine GPS')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          _Hero(tontine: tontine),
          const SectionTitle('Votre groupe'),
          _Stepper(
            icon: Icons.groups_outlined,
            label: 'Membres',
            display: '$_members',
            value: _members,
            min: 4,
            max: 20,
            step: 1,
            onChanged: (v) => setState(() => _members = v),
          ),
          const SizedBox(height: 10),
          _Stepper(
            icon: Icons.savings_outlined,
            label: 'Cotisation par jour',
            display: formatCfa(_daily),
            value: _daily,
            min: 100,
            max: 2000,
            step: 100,
            onChanged: (v) => setState(() => _daily = v),
          ),
          const SizedBox(height: 10),
          _Stepper(
            icon: Icons.sell_outlined,
            label: 'Prix d’un traceur posé',
            display: formatCfa(_price),
            value: _price,
            min: 15000,
            max: 80000,
            step: 5000,
            onChanged: (v) => setState(() => _price = v),
          ),
          const SectionTitle('Ordre des tours'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var turn = 1; turn <= _members; turn++)
                Container(
                  width: 76,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: turn == 1
                        ? ToppColors.sun
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(ToppRadius.control),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Membre $turn',
                        style: TextStyle(
                          fontSize: 12,
                          color: turn == 1
                              ? ToppColors.ink
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        'jour ${tontine.dayOfTurn(turn)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: turn == 1 ? ToppColors.ink : null,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Résumé en grand, sur fond noir, comme un reçu de course.
class _Hero extends StatelessWidget {
  const _Hero({required this.tontine});

  final Tontine tontine;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: Color(0xFFB9BDC4), fontSize: 13);
    Widget figure(String value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          Text(label, style: muted),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: ToppColors.ink,
        borderRadius: BorderRadius.circular(ToppRadius.card + 4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ToppColors.sun,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'Un traceur pour chacun',
                        style: TextStyle(
                          color: ToppColors.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Un traceur acheté tous les ${tontine.daysPerTurn} jours.',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              ExcludeSemantics(
                child: Image.asset('assets/images/tontine.png', width: 110),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              figure('${tontine.totalDays} j', 'pour tout le groupe'),
              figure(formatCfa(tontine.totalPerMember), 'par membre'),
            ],
          ),
        ],
      ),
    );
  }
}

/// Réglage par boutons − et +, plus sûr au doigt qu'un curseur.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.icon,
    required this.label,
    required this.display,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final String display;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget button(IconData icon, String tooltip, int? next) => IconButton(
      tooltip: tooltip,
      onPressed: next == null ? null : () => onChanged(next),
      icon: Icon(icon),
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    );
    return OutlinedCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  display,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          button(
            Icons.remove,
            'Moins : $label',
            value - step >= min ? value - step : null,
          ),
          const SizedBox(width: 6),
          button(
            Icons.add,
            'Plus : $label',
            value + step <= max ? value + step : null,
          ),
        ],
      ),
    );
  }
}
