import 'package:flutter/material.dart';

import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/sync_service.dart';
import '../../data/traccar_client.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({required this.store, super.key});

  final AppStore store;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final _contact = TextEditingController(text: _store.trustedContact);
  late final _api = TextEditingController(text: '${_store.server?.apiUrl ?? ''}');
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
    if (mounted) showMessage(context, 'Serveur enregistré, connexion en cours.');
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
        const SectionTitle('Contact de confiance'),
        TextField(
          controller: _contact,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            hintText: 'Numéro prévenu par SMS en cas de SOS',
          ),
          onChanged: (v) => _store.setTrustedContact(v.trim()),
        ),
        const SectionTitle('Vie privée'),
        DropdownButtonFormField<int>(
          initialValue: _store.retentionDays,
          decoration: const InputDecoration(
            labelText: 'Effacer les trajets après',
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
        const SizedBox(height: 10),
        const Text(
          'Suivre une personne demande toujours son accord. Suivre les '
          'véhicules de ses employés demande une déclaration à la CDP.',
        ),
        const SectionTitle('Serveur Traccar'),
        _buildServerStatus(),
        const SizedBox(height: 14),
        _buildServerForm(),
      ],
    ),
  );

  Widget _buildServerStatus() {
    final waiting = _store.pending;
    final text = switch (_store.syncState) {
      SyncState.notConfigured =>
        'Non connecté. Le suivi de ce téléphone marche sans serveur ; il en '
            'faut un pour les boîtiers GPS.',
      SyncState.upToDate => 'Connecté et à jour.',
      SyncState.offline => 'Serveur injoignable, nouvel essai automatique.',
      SyncState.badToken => 'Jeton refusé par le serveur.',
    };
    return SoftCard(
      child: Text(waiting == 0 ? text : '$text\n$waiting positions gardées.'),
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
