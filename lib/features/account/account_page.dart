import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/demo_data.dart';
import '../../data/sync_service.dart';
import '../../data/traccar_client.dart';
import '../reliability/reliability_card.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({required this.store, super.key});

  final AppStore store;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final _contact = TextEditingController(text: _store.trustedContact);
  late final _api = TextEditingController(
    text: '${_store.server?.apiUrl ?? ''}',
  );
  late final _ingest = TextEditingController(
    text: '${_store.server?.ingestUrl ?? ''}',
  );
  final _token = TextEditingController();
  final _form = GlobalKey<FormState>();

  AppStore get _store => widget.store;

  @override
  void dispose() {
    for (final c in [_contact, _api, _ingest, _token]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connect() async {
    if (!_form.currentState!.validate()) return;
    await _store.saveServer(
      ServerConfig(
        apiUrl: ServerConfig.parseUrl(_api.text)!,
        ingestUrl: ServerConfig.parseUrl(_ingest.text)!,
        token: _token.text.trim(),
      ),
    );
    _token.clear();
    if (mounted) {
      showMessage(context, 'Serveur enregistré, connexion en cours.');
    }
  }

  static String? _validateUrl(String? value) =>
      ServerConfig.parseUrl(value ?? '') == null
      ? 'Adresse complète en https://'
      : null;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Réglages')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        if (_store.thisPhone != null) ...[
          const SectionTitle('Fiabilité du suivi'),
          ReliabilityCard(store: _store),
        ],
        const SectionTitle('Contact de confiance'),
        TextField(
          controller: _contact,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            hintText: 'Numéro pour le SOS par SMS',
            prefixIcon: Icon(Icons.contact_phone_outlined),
          ),
          onChanged: (v) => _store.setTrustedContact(v.trim()),
        ),
        const SectionTitle('Vie privée'),
        DropdownButtonFormField<int>(
          initialValue: _store.retentionDays,
          decoration: const InputDecoration(
            labelText: 'Effacer les trajets après',
            prefixIcon: Icon(Icons.auto_delete_outlined),
          ),
          items: const [
            DropdownMenuItem(value: 7, child: Text('7 jours')),
            DropdownMenuItem(value: 30, child: Text('30 jours')),
            DropdownMenuItem(value: 90, child: Text('90 jours')),
          ],
          onChanged: (days) {
            if (days != null) _store.setRetention(days);
          },
        ),
        const SizedBox(height: 12),
        SoftCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.privacy_tip_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Suivre une personne demande toujours son accord. Suivre les '
                  'véhicules de ses employés demande une déclaration à la CDP.',
                  style: TextStyle(height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('Serveur Traccar'),
        _buildServerStatus(),
        const SizedBox(height: 14),
        _buildServerForm(),
        if (kDebugMode) ..._buildDemo(),
        const SizedBox(height: 36),
        Center(
          child: Image.asset(
            Theme.of(context).brightness == Brightness.dark
                ? 'assets/images/wordmark_dark.png'
                : 'assets/images/wordmark.png',
            height: 32,
            semanticLabel: 'Topp',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '« Topp » veut dire « suivre » en wolof.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );

  /// Outils de test, absents des versions publiées.
  List<Widget> _buildDemo() {
    final loaded = _store.trackers.any(isDemo);
    return [
      const SectionTitle('Données de test'),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Sept traceurs fictifs au Sénégal, avec leurs trajets, une '
              'sortie de zone et un SOS. Visible en mode debug seulement.',
              style: TextStyle(height: 1.4),
            ),
            const SizedBox(height: 12),
            if (loaded)
              TextButton.icon(
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Effacer les exemples'),
                onPressed: () => clearDemoData(_store),
              )
            else
              FilledButton.icon(
                icon: const Icon(Icons.science_outlined),
                label: const Text('Charger des exemples'),
                onPressed: () async {
                  await loadDemoData(_store);
                  if (mounted) showMessage(context, 'Exemples chargés.');
                },
              ),
          ],
        ),
      ),
    ];
  }

  Widget _buildServerStatus() {
    final waiting = _store.pending;
    final scheme = Theme.of(context).colorScheme;
    final (color, icon, title, text) = switch (_store.syncState) {
      SyncState.notConfigured => (
        scheme.onSurfaceVariant,
        Icons.cloud_off_outlined,
        'Non connecté',
        'Le suivi de ce téléphone marche sans serveur ; il en faut un pour '
            'les boîtiers GPS.',
      ),
      SyncState.upToDate => (
        scheme.online,
        Icons.cloud_done_outlined,
        'Connecté',
        'Tout est à jour.',
      ),
      SyncState.offline => (
        scheme.warning,
        Icons.cloud_sync_outlined,
        'Serveur injoignable',
        'Nouvel essai automatique.',
      ),
      SyncState.badToken => (
        scheme.error,
        Icons.key_off_outlined,
        'Jeton refusé',
        'Le serveur n’accepte pas ce jeton.',
      ),
    };
    return OutlinedCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  waiting == 0 ? text : '$text\n$waiting positions gardées.',
                  style: const TextStyle(height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerForm() => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: _api,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'Adresse du serveur'),
          validator: _validateUrl,
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _ingest,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Adresse de réception des positions',
          ),
          validator: _validateUrl,
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _token,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Jeton d’accès'),
          validator: (v) => (v ?? '').trim().isEmpty
              ? 'Créez un jeton dans les préférences de Traccar'
              : null,
        ),
        const SizedBox(height: 14),
        FilledButton(onPressed: _connect, child: const Text('Connecter')),
        if (_store.server != null) ...[
          TextButton(
            onPressed: _store.syncNow,
            child: const Text('Synchroniser maintenant'),
          ),
          TextButton(
            onPressed: _store.disconnectServer,
            child: const Text('Déconnecter'),
          ),
        ],
      ],
    ),
  );
}
