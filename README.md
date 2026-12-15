# Topp

Suivi GPS universel pensé pour le Sénégal. « Topp » veut dire « suivre » en wolof.

Application Android en Flutter. Elle suit ce téléphone sans aucun serveur, et n'importe quel boîtier GPS grâce à un serveur [Traccar](https://www.traccar.org).

## Ce qui marche

- Suivi de ce téléphone, écran éteint compris, avec notification visible.
- Positions gardées hors ligne (SQLite), puis envoyées sans perte ni doublon.
- Carte OpenStreetMap, trajet des dernières 24 h, zone où l'objet peut être quand le signal date.
- Position dite par repère : « à 4 km au nord de Tivaouane » (144 lieux).
- Ajout d'un boîtier en collant un de ses messages : GT06, H02, Coban et OsmAnd sont décodés, Teltonika et JT/T 808 sont reconnus.
- SMS de configuration prêts à envoyer au boîtier.
- Alerte vocale à la sortie d'une zone, partage WhatsApp, SOS par SMS, calcul de tontine.

> Première version : compilée et testée automatiquement, pas encore essayée sur un vrai téléphone. Captures des écrans : branche `captures`.

## Démarrer

```bash
flutter pub get
flutter test
flutter run
```

Flutter 3.41.9 est la version utilisée par la CI. Chaque envoi sur `main` produit aussi un APK : onglet **Actions**, dernière exécution, fichier `topp-apk`.

## Organisation

| Dossier | Rôle |
|---|---|
| `lib/domain` | Règles métier en Dart pur : décodeur, distances, repères, tontine |
| `lib/data` | SQLite, GPS, client Traccar, synchronisation, état (`AppStore`) |
| `lib/features` | Un dossier par écran |
| `lib/core` | Thème, formats, composants partagés |
| `branding` | Logo (SVG et PNG), icône 1024 px et icône Play Store 512 px |
| `tool/brand` | Script qui dessine le logo, les icônes Android et les illustrations |

Pour changer le logo ou une illustration, modifier `tool/brand/generate_brand.py` puis :

```bash
python tool/brand/generate_brand.py <flutter>/bin/cache/artifacts/material_fonts
```

Il faut Python et Pillow (`pip install pillow`). Le script réécrit les icônes de `android/app/src/main/res`, les images de `assets/images` et le dossier `branding`.

L'état tient dans un seul `ChangeNotifier`. C'est suffisant à cette taille et cela évite une dépendance de plus.

## Choix importants

- **Pas de position en arrière-plan permanente.** Un service visible suffit, et la personne suivie le voit.
- **HTTPS obligatoire**, jeton du serveur chiffré par Android, sauvegarde cloud désactivée.
- **Durée de conservation** des trajets : 30 jours par défaut.

## À faire avant une mise en service

- [ ] Faire relire et enregistrer les phrases wolof par un locuteur natif.
- [ ] Vérifier les SMS de configuration avec la notice de chaque boîtier.
- [ ] Remplacer le serveur de tuiles public d'OpenStreetMap, réservé à un usage léger.
- [ ] Créer une vraie clé de signature.
- [ ] Déclarer le traitement à la CDP si des employés sont suivis.
- [ ] Alertes calculées côté serveur : aujourd'hui, l'application doit être ouverte ou en cours de suivi.
- [ ] Paiement Wave et Orange Money, position par bip, entraide Ndimbal.

## Données

Lieux : [GeoNames](https://www.geonames.org) (CC BY 4.0), avec quelques repères ajoutés. Police : Onest (OFL). Carte : © les contributeurs d'OpenStreetMap.
