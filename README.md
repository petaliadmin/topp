# Topp

Suivi GPS universel pensé pour le Sénégal. « Topp » veut dire « suivre » en wolof.

Application Android en Flutter. Elle suit ce téléphone sans aucun serveur, et n'importe quel boîtier GPS grâce à un serveur [Traccar](https://www.traccar.org).

## Ce qui marche

- Suivi de ce téléphone, écran éteint compris, avec notification visible.
- Fiabilité : Topp demande l'accord pour notifier (Android 13 et plus), guide le réglage de l'économie de batterie selon la marque, et reprend le suivi après un redémarrage ou un arrêt imprévu (voir plus bas).
- Positions gardées hors ligne (SQLite), puis envoyées sans perte ni doublon.
- Carte OpenStreetMap, trajet des dernières 24 h, zone où l'objet peut être quand le signal date.
- Position dite par repère : « à 4 km au nord de Tivaouane » (144 lieux).
- Ajout d'un boîtier en collant un de ses messages : GT06, H02, Coban et OsmAnd sont décodés, Teltonika et JT/T 808 sont reconnus.
- SMS de configuration prêts à envoyer au boîtier.
- Alerte vocale à la sortie d'une zone, partage WhatsApp, SOS par SMS, calcul de tontine.
- Onglet **Services** : SOS dépannage (remorquage, carburant, crevaison, batterie, mécanicien), demande de prix d'un traceur, demande d'installation, entretien et démarches (vidange, lavage, assurance, visite technique, pneus neufs, pièces détachées), tontine GPS. Chaque demande part par WhatsApp avec la position du véhicule ; la personne lit le message avant de l'envoyer.

> Testé automatiquement et sur l'émulateur Android 16. Pas encore essayé sur un vrai téléphone : suivre [docs/tests-manuels.md](docs/tests-manuels.md). Captures des écrans : branche `captures`.

## Démarrer

```bash
flutter pub get
flutter test
flutter run
```

Flutter 3.41.9 est la version utilisée par la CI. Chaque envoi sur `main` produit aussi un APK : onglet **Actions**, dernière exécution, fichier `topp-apk`.

### Numéro du service client

Les demandes de l'onglet Services vont au numéro donné à la compilation :

```bash
flutter build apk --dart-define=TOPP_SERVICE_PHONE=+221XXXXXXXXX
```

Sans numéro, WhatsApp demande à qui envoyer, et les boutons SMS et Appeler sont cachés. Aucun prix n'est affiché dans l'application : il dépend des fournisseurs.

## Serveur

Le dossier [`infra/`](infra/README.md) installe Traccar, PostgreSQL, le HTTPS automatique et une sauvegarde quotidienne vérifiée, avec Docker Compose. Coût relevé : environ 7 € HT par mois chez Hetzner, sans le nom de domaine. Le guide va de la commande du serveur jusqu'au premier boîtier affiché dans l'application.

## Organisation

| Dossier | Rôle |
|---|---|
| `lib/domain` | Règles métier en Dart pur : décodeur, distances, repères, tontine |
| `lib/data` | SQLite, GPS, client Traccar, synchronisation, état (`AppStore`) |
| `lib/features` | Un dossier par écran |
| `lib/core` | Thème, formats, composants partagés |
| `branding` | Logo (SVG et PNG), icône 1024 px et icône Play Store 512 px |
| `tool/brand` | Script qui dessine le logo, les icônes Android et les illustrations |
| `infra` | Serveur : Docker Compose, scripts de sauvegarde, boîtier simulé |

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

## Fiabilité du suivi

| Situation | Ce que fait Topp |
|---|---|
| Notifications refusées | Le suivi marche, mais son avis n'est visible que dans le gestionnaire de tâches. **Réglages › Fiabilité du suivi** le signale et ouvre les réglages. |
| Économie de batterie | Bouton vers la page Android, conseil propre à la marque et lien vers [dontkillmyapp.com](https://dontkillmyapp.com). |
| Redémarrage ou mise à jour | Android interdit de relancer le GPS sans ouvrir l'application. Topp affiche « Topp ne suit plus ce téléphone » ; la toucher ouvre Topp, qui reprend le suivi. |
| Arrêt imprévu du GPS | Même notification, et bandeau **Reprendre** dans l'application. |
| Ouverture de Topp | Reprend le suivi s'il avait été démarré et pas arrêté par la personne. |

Le code Android est dans `android/app/src/main/kotlin/sn/topp/app` (API d'Android seulement) ; le pont Dart dans `lib/data/phone_system.dart`.

## À faire avant une mise en service

- [ ] Faire relire et enregistrer les phrases wolof par un locuteur natif.
- [ ] Vérifier les SMS de configuration avec la notice de chaque boîtier.
- [ ] Remplacer le serveur de tuiles public d'OpenStreetMap, réservé à un usage léger.
- [ ] Faire les [tests à la main](docs/tests-manuels.md) sur au moins un Tecno ou Itel et un Samsung.
- [ ] Créer une vraie clé de signature.
- [ ] Déclarer le traitement à la CDP si des employés sont suivis.
- [ ] Alertes calculées côté serveur : aujourd'hui, l'application doit être ouverte ou en cours de suivi.
- [ ] Paiement Wave et Orange Money, position par bip, entraide Ndimbal.

## Données

Lieux : [GeoNames](https://www.geonames.org) (CC BY 4.0), avec quelques repères ajoutés. Police : Onest (OFL). Carte : © les contributeurs d'OpenStreetMap.
