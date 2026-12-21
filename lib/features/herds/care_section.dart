import 'package:flutter/material.dart';

import '../../core/widgets.dart';
import '../../data/api_client.dart';
import '../../data/app_store.dart';
import '../../domain/health.dart';
import '../../domain/herd.dart';

const _months = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

/// « 3 juin 2027 ».
String formatDay(DateTime day) =>
    '${day.day} ${_months[day.month - 1]} ${day.year}';

/// « en retard de 5 jours », « dans 3 jours », « le 3 juin 2027 ».
String describeDue(DateTime due, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final days = DateTime(due.year, due.month, due.day).difference(today).inDays;
  return switch (days) {
    < -1 => 'en retard de ${-days} jours',
    -1 => 'en retard d’un jour',
    0 => 'aujourd’hui',
    1 => 'demain',
    <= 14 => 'dans $days jours',
    _ => 'le ${formatDay(due)}',
  };
}

/// Carnet sanitaire : prochain rappel, soins notés, ajout d'un soin.
class CareSection extends StatefulWidget {
  const CareSection({required this.store, required this.herd, super.key});

  final AppStore store;
  final Herd herd;

  @override
  State<CareSection> createState() => _CareSectionState();
}

class _CareSectionState extends State<CareSection> {
  List<CareEntry>? _entries;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.store.herdCare(widget.herd);
      if (mounted) setState(() => _entries = entries);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _add() async {
    final draft = await showModalBottomSheet<CareDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _CareForm(herd: widget.herd),
      ),
    );
    if (draft == null || !mounted) return;
    try {
      await widget.store.addCare(widget.herd, draft);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _delete(CareEntry entry) async {
    try {
      await widget.store.deleteCare(entry);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final herd = widget.herd;
    final due = herd.nextCareDue;
    final entries = _entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Carnet sanitaire'),
        if (due != null)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: switch (careUrgency(due, now)) {
                CareUrgency.overdue => scheme.errorContainer,
                CareUrgency.soon => scheme.tertiaryContainer,
                CareUrgency.later => scheme.surfaceContainerHigh,
              },
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Prochain rappel : ${herd.nextCareLabel}, ${describeDue(due, now)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        if (_error case final error?) Text(error),
        if (entries == null && _error == null)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (entries != null && entries.isEmpty)
          const Text(
            'Rien de noté. Vaccins, déparasitages et traitements, avec leurs '
            'rappels.',
          ),
        for (final entry in entries ?? const <CareEntry>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(switch (entry.kind) {
              CareKind.vaccination => Icons.vaccines_outlined,
              CareKind.deworming => Icons.medication_outlined,
              CareKind.treatment => Icons.healing_outlined,
              CareKind.vetVisit => Icons.medical_services_outlined,
              CareKind.other => Icons.notes_outlined,
            }),
            title: Text('${entry.label} · ${entry.kind.label.toLowerCase()}'),
            subtitle: Text(
              [
                'Fait le ${formatDay(entry.doneOn)}',
                if (entry.heads case final heads?) '$heads têtes',
                if (entry.nextDue case final next?) 'rappel le ${formatDay(next)}',
              ].join(' · '),
            ),
            trailing: herd.isOwner
                ? IconButton(
                    tooltip: 'Retirer du carnet',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(entry),
                  )
                : null,
          ),
        if (herd.isOwner)
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Noter un soin'),
            onPressed: _add,
          ),
        const SizedBox(height: 4),
        Text(
          'Le calendrier des vaccins se décide avec le vétérinaire ou l’agent '
          'd’élevage.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _CareForm extends StatefulWidget {
  const _CareForm({required this.herd});

  final Herd herd;

  @override
  State<_CareForm> createState() => _CareFormState();
}

class _CareFormState extends State<_CareForm> {
  static const _delays = [(3, '3 mois'), (6, '6 mois'), (12, '1 an')];

  final _label = TextEditingController();
  late final _heads = TextEditingController(text: '${widget.herd.headCount}');
  CareKind _kind = CareKind.vaccination;
  DateTime _doneOn = DateTime.now();
  int? _delayMonths = 12;

  List<String> get _suggestions => switch (_kind) {
    CareKind.vaccination => careSuggestions[widget.herd.species.name] ?? const [],
    CareKind.deworming => const ['Déparasitage interne', 'Déparasitage externe'],
    _ => const [],
  };

  DateTime? get _nextDue => _delayMonths == null
      ? null
      : DateTime(_doneOn.year, _doneOn.month + _delayMonths!, _doneOn.day);

  @override
  void dispose() {
    _label.dispose();
    _heads.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Noter un soin',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final kind in CareKind.values)
                ChoiceChip(
                  label: Text(kind.label),
                  selected: _kind == kind,
                  onSelected: (_) => setState(() => _kind = kind),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _label,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nom du soin'),
            onChanged: (_) => setState(() {}),
          ),
          if (_suggestions.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final name in _suggestions)
                  ActionChip(
                    label: Text(name),
                    onPressed: () => setState(() => _label.text = name),
                  ),
              ],
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Fait le'),
            subtitle: Text(formatDay(_doneOn)),
            trailing: const Text('Changer'),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
                initialDate: _doneOn,
              );
              if (picked != null) setState(() => _doneOn = picked);
            },
          ),
          TextField(
            controller: _heads,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Têtes concernées'),
          ),
          const SizedBox(height: 12),
          const Text('Rappel dans'),
          Wrap(
            spacing: 8,
            children: [
              for (final (months, label) in _delays)
                ChoiceChip(
                  label: Text(label),
                  selected: _delayMonths == months,
                  onSelected: (_) => setState(() => _delayMonths = months),
                ),
              ChoiceChip(
                label: const Text('Pas de rappel'),
                selected: _delayMonths == null,
                onSelected: (_) => setState(() => _delayMonths = null),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _label.text.trim().isEmpty
                ? null
                : () {
                    final heads = int.tryParse(_heads.text.trim());
                    Navigator.of(context).pop(
                      CareDraft(
                        kind: _kind,
                        label: _label.text,
                        doneOn: _doneOn,
                        nextDue: _nextDue,
                        heads: heads != null && heads > 0 ? heads : null,
                      ),
                    );
                  },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}
