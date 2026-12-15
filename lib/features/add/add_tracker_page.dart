import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/frame_decoder.dart';
import '../../domain/protocol.dart';
import '../../domain/tracker.dart';
import '../map/tracker_details.dart';

/// Ajout en trois étapes. Renvoie l'identifiant du traceur créé.
class AddTrackerPage extends StatefulWidget {
  const AddTrackerPage({required this.store, super.key});

  final AppStore store;

  @override
  State<AddTrackerPage> createState() => _AddTrackerPageState();
}

class _AddTrackerPageState extends State<AddTrackerPage> {
  static const _lastStep = 2;

  final _name = TextEditingController();
  final _frame = TextEditingController();
  final _identifier = TextEditingController();
  final _apn = TextEditingController(text: 'internet');
  final _sim = TextEditingController();

  int _step = 0;
  TrackerType _type = TrackerType.moto;
  LinkProtocol? _protocol;
  DecodedFrame? _decoded;
  bool _frameUnknown = false;
  bool _hasConsent = false;
  bool _saving = false;

  AppStore get _store => widget.store;

  bool get _canContinue => switch (_step) {
    0 => _type != TrackerType.person || _hasConsent,
    1 => _protocol != null,
    _ => !_saving && _identifierIsValid,
  };

  bool get _identifierIsValid {
    final kind = _protocol!.identifierKind;
    return kind == IdentifierKind.generated ||
        isValidIdentifier(kind, _identifier.text.trim());
  }

  @override
  void dispose() {
    for (final c in [_name, _frame, _identifier, _apn, _sim]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _next() async {
    if (_step < _lastStep) {
      setState(() => _step++);
      return;
    }
    setState(() => _saving = true);
    final protocol = _protocol!;
    final identifier = protocol == LinkProtocol.phone
        ? AppStore.newPhoneIdentifier()
        : _identifier.text.trim();
    if (_store.trackers.any((t) => t.identifier == identifier)) {
      setState(() => _saving = false);
      showMessage(context, 'Cet appareil est déjà suivi.');
      return;
    }
    final name = _name.text.trim();
    final tracker = await _store.addTracker(
      name: name.isEmpty ? _type.label : name,
      type: _type,
      protocol: protocol,
      identifier: identifier,
    );
    final decoded = _decoded;
    if (decoded != null && decoded.hasPosition) {
      await _store.record(
        tracker.id,
        Fix(
          lat: decoded.lat!,
          lng: decoded.lng!,
          time: DateTime.now(),
          speedKmh: decoded.speedKmh ?? 0,
        ),
        synced: true,
      );
    }
    if (!mounted) return;
    if (tracker.isThisPhone) await startRecording(context, _store);
    if (mounted) Navigator.of(context).pop(tracker.id);
  }

  void _recognize() {
    final decoded = decodeFrame(_frame.text);
    setState(() {
      _decoded = decoded;
      _frameUnknown = decoded == null;
      if (decoded == null) return;
      _protocol = decoded.protocol;
      _identifier.text = decoded.identifier ?? '';
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _step--);
    },
    child: Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          const ['Que suivre ?', 'Quel appareil ?', 'Relier l’appareil'][_step],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(30),
          child: _StepBar(step: _step, count: _lastStep + 1),
        ),
      ),
      body: ListView(
        key: ValueKey(_step),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        children: switch (_step) {
          0 => _buildTypeStep(),
          1 => _buildDeviceStep(),
          _ => _buildLinkStep(),
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            onPressed: _canContinue ? _next : null,
            child: Text(_step == _lastStep ? 'Terminer' : 'Continuer'),
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildTypeStep() => [
    LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * 3) / 4;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final type in TrackerType.values)
              _TypeTile(
                type: type,
                width: width,
                selected: _type == type,
                onTap: () => setState(() => _type = type),
              ),
          ],
        );
      },
    ),
    const SizedBox(height: 24),
    TextField(
      controller: _name,
      maxLength: 30,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: 'Nom',
        hintText: '${_type.label} de Modou',
      ),
    ),
    if (_type == TrackerType.person)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _hasConsent,
        onChanged: (v) => setState(() => _hasConsent = v ?? false),
        title: const Text(
          'Cette personne est d’accord, sait qu’elle est suivie et peut '
          'arrêter à tout moment.',
        ),
      ),
  ];

  List<Widget> _buildDeviceStep() {
    final hasPhone = _store.thisPhone != null;
    return [
      for (final protocol in LinkProtocol.values)
        if (protocol != LinkProtocol.phone || !hasPhone)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ChoiceCard(
              title: protocol.label,
              subtitle: protocol.hint,
              selected: _protocol == protocol,
              onTap: () => setState(() {
                _protocol = protocol;
                if (_decoded?.protocol != protocol) _decoded = null;
              }),
            ),
          ),
      const SizedBox(height: 14),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_awesome, color: ToppColors.blue),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Vous ne connaissez pas le modèle ?',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Collez un message de l’appareil : Topp le reconnaît.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _frame,
              minLines: 2,
              maxLines: 4,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: '*HQ,9170123456,V1,…',
                fillColor: Theme.of(context).colorScheme.surface,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _recognize,
              child: const Text('Reconnaître'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_frameUnknown)
        Text(
          'Message non reconnu. Vérifiez que toute la ligne est copiée.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (_decoded case final decoded?) _buildDecoded(decoded),
    ];
  }

  Widget _buildDecoded(DecodedFrame decoded) {
    final lines = [
      decoded.protocol.label,
      if (decoded.identifier != null) 'Numéro ${decoded.identifier}',
      if (decoded.hasPosition)
        'Position : ${_store.places.describe(decoded.lat!, decoded.lng!)}',
      if (decoded.checksumOk == false)
        'Message abîmé : la position est à vérifier.',
    ];
    return OutlinedCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            decoded.checksumOk == false
                ? Icons.warning_amber_rounded
                : Icons.check_circle,
            color: decoded.checksumOk == false
                ? Theme.of(context).colorScheme.warning
                : Theme.of(context).colorScheme.online,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(lines.join('\n'), style: const TextStyle(height: 1.4)),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLinkStep() {
    final protocol = _protocol!;
    if (protocol == LinkProtocol.phone) {
      return const [
        Text(
          'Android va demander l’accès à la position. Une notification reste '
          'affichée pendant tout le suivi, et les trajets sont gardés dans le '
          'téléphone même sans réseau.',
          style: TextStyle(fontSize: 17, height: 1.4),
        ),
      ];
    }
    final isImei = protocol.identifierKind == IdentifierKind.imei;
    final filled = _identifier.text.trim().isNotEmpty;
    return [
      TextField(
        controller: _identifier,
        autocorrect: false,
        maxLength: isImei ? 15 : 32,
        keyboardType: isImei ? TextInputType.number : TextInputType.text,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: isImei ? 'IMEI (15 chiffres)' : 'Numéro de l’appareil',
          helperText: 'Écrit sur le boîtier ou sa boîte',
          errorText: filled && !_identifierIsValid
              ? 'Numéro incorrect, vérifiez chaque caractère'
              : null,
        ),
      ),
      ..._buildServerSetup(protocol),
    ];
  }

  List<Widget> _buildServerSetup(LinkProtocol protocol) {
    final host = _store.server?.host;
    if (host == null) {
      return const [
        SizedBox(height: 16),
        SoftCard(
          child: Text(
            'Connectez d’abord un serveur dans Réglages pour recevoir ce '
            'boîtier. Vous pouvez déjà l’enregistrer.',
          ),
        ),
      ];
    }
    final messages = protocol.setupSms(apn: _apn.text.trim(), host: host);
    if (messages.isEmpty) {
      return [
        const SectionTitle('Serveur à indiquer à l’appareil'),
        SelectableText('$host, port ${protocol.port}'),
      ];
    }
    return [
      const SizedBox(height: 10),
      TextField(
        controller: _sim,
        keyboardType: TextInputType.phone,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Numéro de la puce du boîtier',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _apn,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Point d’accès internet (APN)',
          helperText: 'À confirmer avec l’opérateur',
        ),
      ),
      const SectionTitle('SMS à envoyer dans l’ordre'),
      for (final (i, message) in messages.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedCard(
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: ToppColors.sun,
                  foregroundColor: ToppColors.ink,
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copier',
                  icon: const Icon(Icons.copy),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: message)),
                ),
                IconButton(
                  tooltip: 'Ouvrir dans les SMS',
                  icon: const Icon(Icons.sms_outlined),
                  onPressed: _sim.text.trim().isEmpty
                      ? null
                      : () => openSms(context, _sim.text.trim(), message),
                ),
              ],
            ),
          ),
        ),
      const Text(
        'Ces commandes utilisent le mot de passe d’usine. Vérifiez-les avec '
        'la notice, puis changez ce mot de passe.',
      ),
    ];
  }
}

/// Barre d'étapes en segments, comme une réservation Airbnb.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.count});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                height: 5,
                decoration: BoxDecoration(
                  color: i <= step ? scheme.onSurface : scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
          const SizedBox(width: 12),
          Text(
            '${step + 1}/$count',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Catégorie en tuile, à la manière des catégories d'Airbnb.
class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final TrackerType type;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.onSurface : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(ToppRadius.control),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: min(width * 0.95, 96),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  type.icon,
                  size: 28,
                  color: selected ? scheme.surface : scheme.onSurface,
                ),
                const SizedBox(height: 6),
                Text(
                  type.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? scheme.surface : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ToppRadius.card),
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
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
                        subtitle,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: selected ? scheme.onSurface : scheme.outlineVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
