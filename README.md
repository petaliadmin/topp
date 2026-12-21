# Topp

Suivi GPS universel pensé pour le Sénégal. « Topp » veut dire « suivre » en wolof.

Trois parties :

| Partie | Dossier | Rôle |
|---|---|---|
| Application | `lib/` | Flutter, Android. Suit le téléphone, garde les positions hors ligne. |
| API | `backend/` | NestJS. Reçoit les positions, applique les règles métier. |
| Base | `supabase/` | PostgreSQL + PostGIS, comptes par téléphone, Row Level Security. |

Les boîtiers GPS passeront par [Traccar](https://www.traccar.org) (lot 2).

```mermaid
flowchart LR
  app[Application Flutter] -- lecture en direct, RLS --> sb[(Supabase)]
  app -- connexion SMS --> sb
  app -- positions, jeton Supabase --> api[API NestJS]
  boitier[Boîtiers GPS] --> traccar[Traccar] -. lot 2 .-> api
  api -- écriture --> sb
```

**Règle de sécurité :** l'application lit directement dans Supabase, protégée par RLS, mais n'y écrit jamais. Toute écriture passe par l'API, qui vérifie les droits.

## Ce qui marche

- Suivi de ce téléphone, écran éteint compris, avec notification visible.
- Positions gardées hors ligne (SQLite), puis envoyées sans perte ni doublon.
- Carte OpenStreetMap, trajet des dernières 24 h, zone où l'objet peut être quand le signal date.
- Position dite par repère : « à 4 km au nord de Tivaouane » (144 lieux).
- Ajout d'un boîtier en collant un de ses messages : GT06, H02, Coban et OsmAnd sont décodés, Teltonika et JT/T 808 sont reconnus.
- SMS de configuration prêts à envoyer au boîtier.
- Alerte vocale à la sortie d'une zone, partage WhatsApp, SOS par SMS, calcul de tontine.

> Première version : compilée et testée automatiquement, pas encore essayée sur un vrai téléphone. Captures des écrans : branche `captures`.

## Base de données

Schéma dans `supabase/migrations`, tests d'accès dans `supabase/tests/database`.

- Positions partitionnées par mois dans le schéma `private`, non exposé.
- `last_positions` : la dernière position de chaque traceur, suivie en temps réel.
- Une position renvoyée après une coupure est ignorée : la clé est (traceur, heure).

```bash
supabase start        # Docker requis
supabase test db      # 24 tests : chacun ne voit que ses données
```

En local, le numéro fictif `+221770000001` reçoit toujours le code `123456`, sans SMS.

## API

```bash
cd backend
cp .env.example .env
npm ci
npm run start:dev     # documentation sur http://localhost:3000/docs
npm test              # tests unitaires
npm run test:e2e      # parcours complets, base Supabase locale démarrée
```

| Route | Rôle |
|---|---|
| `GET /health` | État de l'API et de la base |
| `GET /trackers` | Mes traceurs, avec leur dernière position |
| `POST /trackers` | Ajoute un traceur ; l'identifiant d'un téléphone est créé par le serveur |
| `DELETE /trackers/:id` | Retire un traceur (propriétaire seulement) |
| `POST /trackers/:id/positions` | Lot de 500 positions au plus, sans doublon |

Les jetons sont vérifiés avec les clés publiques du projet Supabase. Limite de 120 requêtes par minute et par compte.

## Application

Sans réglages, l'application fonctionne en **mode local** : rien ne quitte le téléphone. Avec un projet Supabase et l'API, elle demande une connexion par SMS :

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_... \
  --dart-define=API_URL=https://api.exemple.sn
```

La CI lit ces valeurs dans les variables du dépôt (Settings > Secrets and variables > Actions > Variables) pour compiler l'APK. La clé publiable est faite pour être livrée dans l'application ; la clé secrète de Supabase ne doit jamais y figurer.

- L'application lit la carte en direct dans Supabase et envoie ses positions à l'API, par lots, sans doublon.
- Un traceur créé avant la connexion rejoint le compte à la première synchronisation, avec ses positions.
- La déconnexion efface les données du compte de ce téléphone.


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

## Identité visuelle

Le logo, les couleurs, la typographie et les icônes suivent le système de
design « Topp » (repère tissé ; palette sable, nuit, indigo, soleil, latérite).

- Couleurs et thème : `lib/core/theme.dart` (`ToppColors`, `toppTheme`).
- Logo et frise dessinés en Flutter : `lib/core/brand.dart`.
- Icônes du terrain (zébu, bélier, pirogue, moto, mil, eau, famille, zone,
  repère) : police `assets/fonts/ToppIcons.ttf`, codes dans
  `lib/core/topp_icons.dart`. Pour la refaire : `python3 tool/brand/build_icon_font.py`.
- Icône Android et écran de démarrage : `python3 tool/brand/build_android_icons.py`.
