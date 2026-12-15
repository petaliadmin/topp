# Serveur Topp : installation pas à pas

Un seul serveur fait tourner :

| Service | Rôle |
|---|---|
| **Traccar 6.18.1** | Reçoit les boîtiers GPS et les téléphones, sert l'API lue par l'application |
| **PostgreSQL 17** | Garde les comptes, les appareils et les positions |
| **Caddy** | HTTPS automatique (Let's Encrypt) pour l'interface et les téléphones |
| **backup** | Sauvegarde chaque nuit, puis la restaure à part pour vérifier qu'elle est lisible |

Aucun secret n'est dans le dépôt : les mots de passe vont dans `infra/.env`, ignoré par Git, et le jeton de l'application est affiché une seule fois à l'écran.

## Coût mensuel

Prix relevés le 15 décembre 2026 sur les pages officielles. Ils peuvent changer : revérifiez avant de commander.

| Poste | Offre | Prix | Source |
|---|---|---|---|
| Serveur | Hetzner Cloud **CX23** : 2 vCPU, 4 Go de mémoire, 40 Go de disque, 20 To de trafic, en Allemagne ou en Finlande | **5,99 € HT** par mois | [hetzner.com/cloud](https://www.hetzner.com/cloud/cost-optimized/) |
| Copie du serveur | Option « Backups » d'Hetzner : 7 copies quotidiennes du disque | « à partir de 1,098 € HT », proportionnel au serveur : environ **1,20 € HT** pour le CX23 (estimation : 20 %) | même page |
| Nom de domaine | `.sn` ou `.com` | **à vérifier** : aucun prix lisible sur nic.sn, OVH ni Cloudflare | — |
| Certificats HTTPS | Let's Encrypt, par Caddy | gratuit | — |

**Total : environ 7,19 € HT par mois, soit environ 4 700 FCFA** (1 € = 655,957 FCFA), sans le nom de domaine.

- Hetzner affichait le CX23 « actuellement indisponible » le jour du relevé. Si c'est encore le cas, le **CAX11** (Arm, 2 vCPU, 4 Go, 40 Go) coûte 6,49 € HT et fait tourner les mêmes images.
- Pour comparer : DigitalOcean facture 24 $ par mois pour 2 vCPU et 4 Go, plus 30 % pour des sauvegardes quotidiennes ([page des prix](https://www.digitalocean.com/pricing/droplets)).
- La TVA dépend du pays de facturation : demandez à votre comptable si elle s'applique pour une entreprise au Sénégal.
- Les serveurs sont en Europe. Quelques dixièmes de seconde de délai ne gênent pas le suivi GPS.

> Je n'ai rien commandé. Une commande, même à quelques euros, se fait avec votre accord.

## Avant de commencer

- Un compte Hetzner (ou un autre hébergeur) et une carte de paiement.
- Un nom de domaine, par exemple `exemple.sn`.
- Sur votre ordinateur, une clé SSH : `ssh-keygen -t ed25519`.

## 1. Créer le serveur

1. Console Hetzner › **Add Server** : emplacement Nuremberg ou Helsinki, image **Ubuntu 24.04**, type **CX23**.
2. Ajoutez votre clé SSH publique (`~/.ssh/id_ed25519.pub`). N'activez pas de mot de passe root.
3. Cochez **Backups**.
4. Créez un **Firewall** dans la console et attachez-le au serveur, avec ces seules entrées :

| Port | Protocole | Pour |
|---|---|---|
| 22 | TCP | SSH, **seulement depuis votre adresse IP** |
| 80, 443 | TCP | HTTPS (80 sert seulement à obtenir le certificat) |
| 5001 | TCP | Coban TK103 |
| 5013 | TCP | SinoTrack H02 |
| 5015 | TCP | JT/T 808 |
| 5023 | TCP | Concox GT06 |
| 5027 | TCP | Teltonika |

Le pare-feu de l'hébergeur est important : sur le serveur lui-même, Docker ouvre ses ports **sans passer par `ufw`**. La base de données (5432) et Traccar en direct (8082, 5055) ne sont publiés nulle part.

## 2. Nom de domaine

Chez votre registraire, créez deux enregistrements **A** vers l'adresse IPv4 du serveur :

- `gps.exemple.sn` : interface et API ;
- `positions.gps.exemple.sn` : réception des positions des téléphones.

Attendez qu'ils répondent : `ping gps.exemple.sn` doit afficher l'adresse du serveur.

## 3. Installer Docker

```bash
ssh root@ADRESSE_DU_SERVEUR
apt update && apt upgrade -y
curl -fsSL https://get.docker.com | sh
```

## 4. Récupérer la configuration

```bash
git clone https://github.com/petaliadmin/topp.git /opt/topp
cd /opt/topp/infra
cp .env.example .env
chmod 600 .env
nano .env
```

Dans `.env` :

- `POSTGRES_PASSWORD` : la sortie de `openssl rand -base64 32` ;
- `DOMAIN`, `INGEST_DOMAIN` : les deux noms de l'étape 2 ;
- `ACME_EMAIL` : votre adresse, pour les avis de Let's Encrypt.

## 5. Démarrer, sans encore ouvrir l'interface au public

```bash
docker compose up -d postgres traccar backup
docker compose run --rm tools python /scripts/init_admin.py
```

Le script demande deux mots de passe (12 caractères au moins), puis :

1. crée le compte **administrateur** `admin@topp.local` ;
2. **ferme l'inscription libre** : sinon n'importe qui pourrait se créer un compte ;
3. crée le compte **application**, sans droits d'administration, et affiche son **jeton**, valable 365 jours.

Notez les mots de passe dans un gestionnaire de mots de passe. Gardez le jeton pour l'étape 7 : il n'est écrit dans aucun fichier.

On démarre Caddy seulement après : avant le script, le premier venu qui ouvrirait l'interface deviendrait administrateur.

## 6. Ouvrir le HTTPS

```bash
docker compose up -d caddy
docker compose logs caddy | grep -i certificate
```

Ouvrez `https://gps.exemple.sn` : la page de connexion de Traccar s'affiche, avec le cadenas.

## 7. Relier l'application

Dans Topp › **Réglages › Serveur Traccar** :

| Champ | Valeur |
|---|---|
| Adresse du serveur | `https://gps.exemple.sn` |
| Adresse de réception des positions | `https://positions.gps.exemple.sn` |
| Jeton d'accès | le jeton de l'étape 5 |

Puis **Connecter** : la carte affiche « À jour ».

## 8. Essayer avec un boîtier simulé

Sur le serveur :

```bash
docker compose run --rm tools python /scripts/simulate_device.py 9170000001 14.69281 -17.44672
```

Dans Topp, ajoutez un traceur **SinoTrack ST-901 (H02)** avec l'identifiant `9170000001`. Il apparaît à Dakar en moins d'une minute.

Depuis votre ordinateur, la même commande teste aussi le pare-feu : `DEVICE_HOST=gps.exemple.sn python infra/scripts/simulate_device.py 9170000001`.

## Sauvegardes

- Chaque nuit à 3 h (heure de Dakar), une copie de la base est écrite dans `infra/backups/`, puis restaurée dans une base à part et comparée à la vraie. Le résultat est dans `infra/backups/last-restore-test.txt`.
- Les copies sont gardées 14 jours (`BACKUP_KEEP_DAYS`).
- Faire une copie tout de suite : `docker compose run --rm -e BACKUP_NOW=1 backup`.
- Ces copies sont sur le même disque que la base. Si le serveur disparaît, ce sont les **Backups Hetzner** de l'étape 1 qui sauvent les données. Pour une copie hors d'Hetzner, récupérez de temps en temps la dernière : `scp root@ADRESSE:/opt/topp/infra/backups/traccar-*.dump .`

### Restaurer après un accident

Procédure essayée sur une copie de test :

```bash
cd /opt/topp/infra
docker compose stop traccar backup
docker compose exec -T postgres dropdb -U traccar traccar
docker compose exec -T postgres createdb -U traccar traccar
docker compose exec -T postgres pg_restore -U traccar -d traccar --no-owner < backups/traccar-AAAAMMJJ-HHMM.dump
docker compose start traccar backup
```

## Mettre à jour Traccar

1. Lisez les notes de version : <https://github.com/traccar/traccar/releases>.
2. Faites une copie : `docker compose run --rm -e BACKUP_NOW=1 backup`.
3. Changez le numéro de version de `traccar/traccar` dans `docker-compose.yml`, puis `docker compose up -d traccar`.

## Ajouter un protocole de boîtier

Traccar 6 enregistre la liste des protocoles **dans la base au premier démarrage**. Changer `PROTOCOLS_ENABLE` ensuite ne suffit pas. Pour activer, par exemple, `tk103` sur 5002 :

```bash
docker compose exec postgres psql -U traccar -c \
  "UPDATE tc_protocols SET transport = 'ALL', port = 5002 WHERE protocol = 'tk103'"
docker compose restart traccar
```

Ajoutez aussi le port dans `docker-compose.yml` et dans le pare-feu.

## Essai sur un ordinateur

Sans domaine ni HTTPS, avec Docker Desktop :

```bash
cd infra
cp .env.example .env   # puis un mot de passe quelconque
docker compose -f docker-compose.yml -f docker-compose.local.yml up -d
docker compose -f docker-compose.yml -f docker-compose.local.yml run --rm tools python /scripts/end_to_end.py
```

L'émulateur Android joint alors Traccar par `http://10.0.2.2:8082` (positions : `http://10.0.2.2:5055`). La CI refait cet essai à chaque pull request (job `serveur`).

## Ce qui n'est pas encore fait

- Surveillance et alerte si le serveur tombe ou si le disque se remplit.
- Copie automatique des sauvegardes hors du serveur.
- Effacement automatique des vieilles positions côté serveur.
