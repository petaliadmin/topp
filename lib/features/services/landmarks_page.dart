import 'package:flutter/material.dart';

import '../../core/widgets.dart';
import '../../data/app_store.dart';

/// Lieux personnels. Ils restent sur ce téléphone.
class LandmarksPage extends StatelessWidget {
  const LandmarksPage({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mes repères')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          const SoftCard(
            child: Text(
              'Pour ajouter un repère, ouvrez un traceur sur la carte puis '
              'touchez l’icône signet à côté de sa position. Les repères '
              'restent sur ce téléphone.',
            ),
          ),
          const SizedBox(height: 8),
          for (final place in store.landmarks.reversed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bookmark),
              title: Text(place.name),
              subtitle: Text(
                '${place.lat.toStringAsFixed(5)}, '
                '${place.lng.toStringAsFixed(5)}',
              ),
              trailing: IconButton(
                tooltip: 'Supprimer ${place.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => store.removeLandmark(place),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Demande un nom puis enregistre le lieu comme repère.
Future<void> askLandmarkName(
  BuildContext context,
  AppStore store,
  double lat,
  double lng,
) async {
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Nouveau repère'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Nom du lieu',
          hintText: 'champ de Modou',
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (name == null || name.trim().isEmpty) return;
  await store.addLandmark(name, lat, lng);
  if (context.mounted) showMessage(context, 'Repère « ${name.trim()} » ajouté.');
}
