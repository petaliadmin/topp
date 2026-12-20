import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../domain/tontine.dart';

/// Calcule une tontine pour équiper tout un groupe, un traceur à la fois.
class TontinePage extends StatefulWidget {
  const TontinePage({super.key});

  @override
  State<TontinePage> createState() => _TontinePageState();
}

class _TontinePageState extends State<TontinePage> {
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
    return Scaffold(
      appBar: AppBar(title: const Text('Tontine GPS')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          SoftCard(
            child: Text(
              'Un traceur acheté tous les ${tontine.daysPerTurn} jours. '
              'Tout le monde est équipé en ${tontine.totalDays} jours, pour '
              '${formatCfa(tontine.totalPerMember)} par membre.',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Stepper(
            label: 'Membres : $_members',
            value: _members,
            min: 4,
            max: 20,
            step: 1,
            onChanged: (v) => setState(() => _members = v),
          ),
          _Stepper(
            label: 'Cotisation par jour : ${formatCfa(_daily)}',
            value: _daily,
            min: 100,
            max: 2000,
            step: 100,
            onChanged: (v) => setState(() => _daily = v),
          ),
          _Stepper(
            label: 'Prix d’un traceur posé : ${formatCfa(_price)}',
            value: _price,
            min: 15000,
            max: 80000,
            step: 5000,
            onChanged: (v) => setState(() => _price = v),
          ),
          const SectionTitle('Ordre des tours'),
          for (var turn = 1; turn <= _members; turn++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Membre $turn'),
                  Text(
                    'jour ${tontine.dayOfTurn(turn)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
      Slider(
        value: value.toDouble(),
        min: min.toDouble(),
        max: max.toDouble(),
        divisions: (max - min) ~/ step,
        onChanged: (v) => onChanged(v.round()),
      ),
    ],
  );
}
