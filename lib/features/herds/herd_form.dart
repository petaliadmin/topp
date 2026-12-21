import 'package:flutter/material.dart';

import '../../domain/herd.dart';

/// Distances proposées pour l'alerte d'animal isolé.
const isolationChoices = [300, 500, 1000, 2000];

String formatDistance(int meters) =>
    meters < 1000 ? '$meters m' : '${meters ~/ 1000} km';

/// Saisie d'un troupeau : nom, espèce, effectif, alerte d'isolement.
Future<HerdDraft?> showHerdForm(BuildContext context, {Herd? herd}) =>
    showModalBottomSheet<HerdDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _HerdForm(herd: herd),
      ),
    );

class _HerdForm extends StatefulWidget {
  const _HerdForm({this.herd});

  final Herd? herd;

  @override
  State<_HerdForm> createState() => _HerdFormState();
}

class _HerdFormState extends State<_HerdForm> {
  late final _name = TextEditingController(text: widget.herd?.name ?? '');
  late final _count = TextEditingController(
    text: widget.herd?.headCount.toString() ?? '',
  );
  late Species _species = widget.herd?.species ?? Species.bovins;
  late int? _isolation = widget.herd == null ? 500 : widget.herd!.isolationM;

  int? get _headCount {
    final n = int.tryParse(_count.text.trim());
    return n != null && n >= 1 && n <= 10000 ? n : null;
  }

  bool get _valid => _name.text.trim().isNotEmpty && _headCount != null;

  @override
  void dispose() {
    _name.dispose();
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.herd == null ? 'Nouveau troupeau' : 'Modifier le troupeau',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nom',
              hintText: 'Troupeau de Samba',
            ),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final species in Species.values)
                ChoiceChip(
                  label: Text(species.label),
                  selected: _species == species,
                  onSelected: (_) => setState(() => _species = species),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _count,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Nombre de bêtes',
              helperText: 'Toutes, avec ou sans collier',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          const Text('Alerte si un collier s’écarte des autres de plus de'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('Jamais'),
                selected: _isolation == null,
                onSelected: (_) => setState(() => _isolation = null),
              ),
              for (final meters in isolationChoices)
                ChoiceChip(
                  label: Text(formatDistance(meters)),
                  selected: _isolation == meters,
                  onSelected: (_) => setState(() => _isolation = meters),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _valid
                ? () => Navigator.of(context).pop(
                    HerdDraft(
                      name: _name.text,
                      species: _species,
                      headCount: _headCount!,
                      isolationM: _isolation,
                    ),
                  )
                : null,
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}
