import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/launch.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api_client.dart';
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
  late TrackerType _type = _store.activeDomain.defaultType;
  bool _allTypes = false;
  LinkProtocol? _protocol;
  DecodedFrame? _decoded;
  bool _frameUnknown = false;
  bool _hasConsent = false;
  bool _saving = false;

  AppStore get _store => widget.store;

  /// Les types du domaine d'abord ; « Autres » montre le reste.
  List<TrackerType> get _visibleTypes {
    final first = _store.activeDomain.types;
    return [
      ...first,
      if (_allTypes) ...TrackerType.values.where((t) => !first.contains(t)),
    ];
  }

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
    final protocol = _protocol!;
    final identifier = protocol == LinkProtocol.phone
        ? null
        : _identifier.text.trim();
    if (_store.trackers.any((t) => t.identifier == identifier)) {
      showMessage(context, 'Cet appareil est déjà suivi.');
      return;
    }
    setState(() => _saving = true);
    final name = _name.text.trim();
    final Tracker tracker;
    try {
      tracker = await _store.addTracker(
        name: name.isEmpty ? _type.label : name,
        type: _type,
        protocol: protocol,
        identifier: identifier,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(
        context,
        e.isOffline
            ? 'Il faut internet pour ajouter un traceur. Réessayez une fois '
                  'connecté.'
            : e.message,
      );
      return;
    }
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
        title: Text(
          const [
            'Que suivre ?',
            'Quel appareil ?',
            'Relier l’appareil',
          ][_step],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(value: (_step + 1) / (_lastStep + 1)),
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
    Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final type in _visibleTypes)
          ChoiceChip(
            avatar: Icon(type.icon),
            label: Text(type.label),
            padding: const EdgeInsets.all(12),
            selected: _type == type,
            showCheckmark: false,
            onSelected: (_) => setState(() => _type = type),
          ),
        if (!_allTypes)
          ActionChip(
            avatar: const Icon(Icons.more_horiz),
            label: const Text('Autres'),
            padding: const EdgeInsets.all(12),
            onPressed: () => setState(() => _allTypes = true),
          ),
      ],
    ),
    const SizedBox(height: 22),
    TextField(
      controller: _name,
      maxLength: 30,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: 'Nom',
        hintText: _type == _store.activeDomain.defaultType
            ? _store.activeDomain.nameHint
            : '${_type.label} de Modou',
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
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            selected: _protocol == protocol,
            selectedTileColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
            title: Text(protocol.label),
            subtitle: Text(protocol.hint),
            trailing: _protocol == protocol
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () => setState(() {
              _protocol = protocol;
              if (_decoded?.protocol != protocol) _decoded = null;
            }),
          ),
      const SectionTitle('Vous ne connaissez pas le modèle ?'),
      TextField(
        controller: _frame,
        minLines: 2,
        maxLines: 4,
        autocorrect: false,
        decoration: const InputDecoration(
          hintText: 'Collez un message envoyé par l’appareil',
        ),
      ),
      const SizedBox(height: 10),
      FilledButton(onPressed: _recognize, child: const Text('Reconnaître')),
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
    return SoftCard(child: Text(lines.join('\n')));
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
    final host = _store.gpsServerHost;
    if (host == null) {
      return const [
        SizedBox(height: 16),
        SoftCard(
          child: Text(
            'La réception des boîtiers arrive avec le serveur GPS. Vous '
            'pouvez déjà enregistrer celui-ci : il apparaîtra sur la carte '
            'dès que le serveur sera en service.',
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
      for (final message in messages)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            message,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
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
      const Text(
        'Ces commandes utilisent le mot de passe d’usine. Vérifiez-les avec '
        'la notice, puis changez ce mot de passe.',
      ),
    ];
  }
}
