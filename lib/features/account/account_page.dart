import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/sync_service.dart';
import '../../domain/phone_number.dart';
import '../domain/domain_picker_page.dart';
import '../reliability/reliability_card.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({required this.store, super.key});

  final AppStore store;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final _contact = TextEditingController(text: _store.trustedContact);

  AppStore get _store => widget.store;

  @override
  void dispose() {
    _contact.dispose();
    super.dispose();
  }

  Future<void> _confirmSignOut() async {
    final waiting = _store.pending;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Se déconnecter ?'),
        content: Text(
          waiting == 0
              ? 'Vos traceurs restent sur votre compte. Ils seront effacés de '
                    'ce téléphone.'
              : '$waiting positions n’ont pas encore été envoyées : elles '
                    'seront perdues. Reconnectez-vous à internet d’abord si '
                    'possible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await _store.signOut();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Réglages')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        const SectionTitle('Compte'),
        _buildAccount(),
        const SectionTitle('Domaine'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.dashboard_customize_outlined),
          title: Text(_store.activeDomain.label),
          subtitle: Text(_store.activeDomain.tagline),
          trailing: const Text('Changer'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => DomainPickerPage(store: _store, changing: true),
            ),
          ),
        ),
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
        if (!_store.isLocalOnly) ...[
          const SizedBox(height: 28),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: _confirmSignOut,
            child: const Text('Se déconnecter'),
          ),
        ],
        const SizedBox(height: 28),
        const PetaliaSignature(),
      ],
    ),
  );

  Widget _buildAccount() {
    if (_store.isLocalOnly) {
      return const SoftCard(
        child: Text(
          'Cette version fonctionne sans compte : vos traceurs et vos trajets '
          'restent sur ce téléphone.',
        ),
      );
    }
    final phone = _store.accountPhone;
    final waiting = _store.pending;
    final status = switch (_store.syncState) {
      SyncState.syncing => 'Synchronisation…',
      SyncState.upToDate => 'À jour.',
      SyncState.offline => 'Hors ligne : nouvel essai automatique.',
      SyncState.signedOut => 'Session expirée : reconnectez-vous.',
      SyncState.localOnly => 'Mode local.',
    };
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            phone == null ? 'Connecté' : formatSenegalMobile(phone),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            waiting == 0
                ? status
                : '$status\n$waiting positions attendent le réseau.',
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            icon: const Icon(Icons.sync),
            label: const Text('Synchroniser maintenant'),
            onPressed: _store.syncState == SyncState.syncing
                ? null
                : _store.syncNow,
          ),
        ],
      ),
    );
  }
}
