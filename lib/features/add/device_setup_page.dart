import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/launch.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../domain/device_setup.dart';
import '../../domain/protocol.dart';
import '../../domain/tracker.dart';

/// Réglage guidé d'un boîtier GPS par SMS : l'application prépare chaque
/// message, ouvre les SMS en un geste, puis montre quand le boîtier répond.
/// Les SMS partent de l'application SMS du téléphone : Topp ne demande pas
/// le droit d'envoyer des SMS lui-même.
class DeviceSetupPage extends StatefulWidget {
  const DeviceSetupPage({required this.store, required this.tracker, super.key});

  final AppStore store;
  final Tracker tracker;

  @override
  State<DeviceSetupPage> createState() => _DeviceSetupPageState();
}

class _DeviceSetupPageState extends State<DeviceSetupPage> {
  late final DeviceProfile _saved =
      widget.store.deviceProfiles[widget.tracker.id] ?? const DeviceProfile();
  late final _sim = TextEditingController(text: _saved.sim);
  late final _apn = TextEditingController(
    text: _saved.apn.isNotEmpty ? _saved.apn : (_saved.operator.apn ?? ''),
  );
  late final _password = TextEditingController(
    text: _saved.password ?? DeviceSetup.factoryPassword(_protocol) ?? '',
  );
  late final _newPassword = TextEditingController(text: _randomPassword());
  late MobileOperator _operator = _saved.operator;
  late ReportRate _rate =
      _saved.rate ?? ReportRate.suggestedFor(widget.tracker.type);

  /// Conseillé tant que le boîtier garde son mot de passe d'usine.
  late bool _changePassword =
      _password.text == DeviceSetup.factoryPassword(_protocol);
  final Set<String> _sent = {};
  Timer? _poll;

  LinkProtocol get _protocol => widget.tracker.protocol;
  int? get _passwordLength => DeviceSetup.passwordLength(_protocol);

  String _randomPassword() {
    final length = _passwordLength;
    if (length == null) return '';
    final random = Random.secure();
    String next;
    do {
      next = List.generate(length, (_) => random.nextInt(10)).join();
    } while (next == DeviceSetup.factoryPassword(_protocol));
    return next;
  }

  DeviceSetup? get _setup {
    final host = widget.store.gpsServerHost;
    if (host == null) return null;
    return DeviceSetup(
      protocol: _protocol,
      host: host,
      apn: _apn.text.trim(),
      rate: _rate,
      password: _passwordLength == null ? null : _password.text.trim(),
      newPassword: _passwordLength != null && _changePassword
          ? _newPassword.text.trim()
          : null,
    );
  }

  @override
  void initState() {
    super.initState();
    // Écran ouvert : on relit le serveur souvent pour voir le boîtier arriver.
    _poll = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(widget.store.refreshNow()),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    for (final c in [_sim, _apn, _password, _newPassword]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send(SetupCommand command) async {
    final isPasswordChange = command.purpose == 'Nouveau mot de passe';
    await widget.store.saveDeviceProfile(
      widget.tracker.id,
      DeviceProfile(
        sim: _sim.text.trim(),
        operator: _operator,
        apn: _apn.text.trim(),
        rate: _rate,
        // Gardé tel qu'envoyé : c'est lui qu'il faudra la prochaine fois.
        password: _passwordLength == null
            ? null
            : (isPasswordChange
                  ? _newPassword.text.trim()
                  : _password.text.trim()),
      ),
    );
    if (!mounted) return;
    setState(() => _sent.add(command.text));
    await openSms(context, _sim.text.trim(), command.text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Régler ${widget.tracker.name}')),
    body: ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          _StatusCard(store: widget.store, tracker: widget.tracker),
          ..._buildBody(context),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Terminé'),
        ),
      ),
    ),
  );

  List<Widget> _buildBody(BuildContext context) {
    final setup = _setup;
    if (setup == null) {
      return const [
        SizedBox(height: 16),
        SoftCard(
          child: Text(
            'Le serveur qui reçoit les boîtiers n’est pas encore en service. '
            'Revenez ici quand il le sera : les SMS de réglage seront prêts.',
          ),
        ),
      ];
    }
    if (!setup.usesSms) {
      return [
        const SectionTitle('Serveur à indiquer à l’appareil'),
        SelectableText(
          '${setup.host}, port ${_protocol.port}',
          style: const TextStyle(fontSize: 18, fontFamily: 'monospace'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Ce modèle se règle avec l’outil du fabricant (application ou '
          'logiciel). Indiquez-y cette adresse et ce port, en TCP.',
        ),
      ];
    }
    final problem = setup.problem;
    final sim = _sim.text.trim();
    final canSend = problem == null && sim.length >= 7;
    return [
      const SectionTitle('La puce du boîtier'),
      TextField(
        controller: _sim,
        keyboardType: TextInputType.phone,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Numéro de la puce',
          helperText: 'Avec du crédit internet et SMS',
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          for (final operator in MobileOperator.values)
            ChoiceChip(
              label: Text(operator.label),
              selected: _operator == operator,
              onSelected: (_) => setState(() {
                _operator = operator;
                _apn.text = operator.apn ?? '';
              }),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _apn,
        autocorrect: false,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Point d’accès internet (APN)',
          helperText: _operator.apn == null
              ? 'Demandez-le à votre opérateur (service client)'
              : 'Valeur habituelle ; à confirmer en cas d’échec',
        ),
      ),
      const SectionTitle('Fréquence d’envoi'),
      Wrap(
        spacing: 8,
        children: [
          for (final rate in ReportRate.values)
            ChoiceChip(
              label: Text(rate.label),
              selected: _rate == rate,
              onSelected: (_) => setState(() => _rate = rate),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(_rate.detail),
      ),
      if (_passwordLength != null) ..._buildPassword(),
      const SectionTitle('SMS à envoyer, dans l’ordre'),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            problem,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        )
      else if (!canSend)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Indiquez le numéro de la puce pour envoyer.'),
        ),
      for (final (index, command) in setup.commands.indexed)
        _CommandTile(
          number: index + 1,
          command: command,
          sent: _sent.contains(command.text),
          onSend: canSend ? () => _send(command) : null,
        ),
      const SizedBox(height: 8),
      const Text(
        'Attendez la réponse du boîtier avant le SMS suivant. Sans réponse '
        'après 2 minutes, vérifiez le crédit de la puce et renvoyez.',
      ),
    ];
  }

  List<Widget> _buildPassword() {
    final length = _passwordLength!;
    return [
      const SectionTitle('Mot de passe du boîtier'),
      TextField(
        controller: _password,
        keyboardType: TextInputType.number,
        maxLength: length,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Mot de passe actuel',
          helperText:
              'D’usine : ${DeviceSetup.factoryPassword(_protocol)}',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _changePassword,
        onChanged: (v) => setState(() => _changePassword = v),
        title: const Text('Changer le mot de passe (conseillé)'),
        subtitle: const Text(
          'Sinon, un voleur qui connaît le numéro de la puce peut détourner '
          'le boîtier par SMS.',
        ),
      ),
      if (_changePassword)
        TextField(
          controller: _newPassword,
          keyboardType: TextInputType.number,
          maxLength: length,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Nouveau mot de passe',
            helperText: 'Gardé sur ce téléphone ; notez-le aussi à part',
          ),
        ),
    ];
  }
}

class _CommandTile extends StatelessWidget {
  const _CommandTile({
    required this.number,
    required this.command,
    required this.sent,
    required this.onSend,
  });

  final int number;
  final SetupCommand command;
  final bool sent;
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final reply = command.reply;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 14,
              child: sent
                  ? const Icon(Icons.check, size: 16)
                  : Text('$number'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(command.purpose),
                  // Espaces rendus visibles (deux en tête chez Teltonika) ;
                  // le bouton Copier donne le vrai texte.
                  Text(
                    command.text.replaceAll(' ', '\u2423'),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (reply != null)
                    Text(
                      'Réponse attendue : « $reply »',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Copier',
              icon: const Icon(Icons.copy),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: command.text)),
            ),
            IconButton.filledTonal(
              tooltip: 'Envoyer par SMS',
              icon: const Icon(Icons.sms_outlined),
              onPressed: onSend,
            ),
          ],
        ),
      ),
    );
  }
}

/// État de la liaison, relu au serveur toutes les 15 secondes.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.store, required this.tracker});

  final AppStore store;
  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final state = DeviceLinkState.of(
      seenAt: store.deviceSeen[tracker.id],
      lastFixAt: store.lastFixes[tracker.id]?.time,
      now: DateTime.now(),
    );
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (state) {
      DeviceLinkState.waiting => (Icons.hourglass_empty, scheme.outline),
      DeviceLinkState.connectedNoFix => (Icons.satellite_alt, scheme.tertiary),
      DeviceLinkState.working => (Icons.check_circle, scheme.primary),
      DeviceLinkState.silent => (Icons.signal_cellular_off, scheme.error),
    };
    return SoftCard(
      child: Row(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(state.detail),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
