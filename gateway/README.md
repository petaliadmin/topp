# Passerelle des boîtiers GPS

Les colliers et traceurs GPS n'utilisent pas HTTP. Ils ouvrent une connexion
TCP vers un serveur et y envoient des trames binaires ou texte. Ce service
reçoit ces connexions, décode les trames et range les positions dans la même
base que l'application.

Les déclencheurs de la base traitent ensuite ces positions comme celles d'un
téléphone. Les zones, les sorties de nuit, le vol, l'isolement et
l'immobilité marchent donc sans rien changer.

```
collier GT06 ──TCP 5023──┐
SinoTrack H02 ─TCP 5013──┤                        ┌─ déclencheurs → alertes
JT/T 808 ─────TCP 5015──┼─► passerelle ─► Postgres (Supabase) ─┤
Teltonika ────TCP 5027──┘     (ce dossier)        └─ application (synchro)
```

Vercel ne garde pas de connexion TCP ouverte. La passerelle doit donc tourner
sur un petit serveur (VPS) toujours allumé. L'API, elle, reste sur Vercel.

## Protocoles

| Protocole | Port | Boîtiers courants | Identifiant à saisir dans l'app |
|---|---|---|---|
| GT06 | 5023 | Concox, Jimi, la plupart des colliers solaires 4G « GT06 » | IMEI (15 chiffres) |
| H02 | 5013 | SinoTrack ST-901/ST-905, TK-905 | Numéro inscrit sur le boîtier |
| JT/T 808 | 5015 | Beaucoup de traceurs et colliers 4G chinois | Numéro du terminal |
| Teltonika | 5027 | FMB, TAT, TMT (codecs 8 et 8E) | IMEI |

Pour chaque protocole, la passerelle :

- vérifie le contrôle d'intégrité de chaque trame (CRC-X25, CRC-16/IBM ou
  « ou exclusif ») ;
- n'accuse réception qu'après l'enregistrement en base. Si la base ne répond
  pas, le boîtier garde ses positions et les renvoie plus tard ;
- refuse les boîtiers qui ne sont enregistrés par aucun utilisateur ;
- écarte les positions sans GPS établi, en (0, 0), plus vieilles que 30 jours
  ou datées dans le futur. Ce sont les mêmes règles que pour l'API ;
- reporte sur la position suivante la batterie annoncée dans le battement de
  cœur (GT06).

## Lancer sur un serveur

Il faut un serveur Linux avec Docker : 1 vCPU et 1 Go de mémoire suffisent
pour plusieurs milliers de boîtiers.

```sh
git clone https://github.com/petaliadmin/topp && cd topp/gateway
cp .env.example .env     # puis y coller DATABASE_URL (adresse Postgres de Supabase)
chmod 600 .env
docker compose up -d --build
curl -s http://127.0.0.1:8080/health     # {"status":"ok",...}
```

Ouvrez ensuite les ports 5023, 5013, 5015 et 5027 en TCP dans le pare-feu du
serveur. Le port 8080 reste fermé à l'extérieur.

Pour `DATABASE_URL`, choisissez de préférence l'adresse du **pooler en mode
session** de Supabase (port 5432 de `pooler.supabase.com`). Elle passe en IPv4,
ce que tous les hébergeurs ne savent pas faire avec l'adresse directe.

## Régler un boîtier

Envoyez ces SMS au numéro de la puce du boîtier. Remplacez `IP` par l'adresse
du serveur. Le mot de passe d'usine est souvent `123456` ; changez-le.

- GT06 / Concox : `SERVER,0,IP,5023,0#` puis `GMT,E,0,0#` (heures en UTC)
- SinoTrack H02 : `8040000 IP 5013` (le format dépend du modèle)
- JT/T 808 : voir la notice ; le serveur est souvent `IP,5015`
- Teltonika : via le Configurator ou `  setparam 2004:IP;2005:5027;2006:0` (deux espaces au début si aucun identifiant SMS n'est défini)

L'application affiche déjà ces messages à l'ajout d'un boîtier
(`lib/domain/protocol.dart`).

## Variables

| Variable | Défaut | Rôle |
|---|---|---|
| `DATABASE_URL` | — | Adresse Postgres (obligatoire, secrète) |
| `PORT_GT06`, `PORT_H02`, `PORT_JT808`, `PORT_TELTONIKA` | 5023, 5013, 5015, 5027 | Ports d'écoute |
| `HEALTH_PORT` | 8080 | Page `/health` |
| `IDLE_TIMEOUT_MS` | 1 200 000 | Déconnexion d'un boîtier muet (il se reconnecte seul) |
| `MAX_CONNECTIONS` | 5 000 | Par protocole |

## Protections

- Une connexion qui ne s'identifie pas dans ses 4 premiers Ko est fermée.
- Le tampon d'une connexion est limité à 64 Ko.
- Si une même connexion change d'identifiant, elle est fermée.
- Les journaux sont en JSON. Ils ne montrent que les 4 derniers chiffres des
  identifiants et ne contiennent aucune position.
- Le conteneur tourne sans droits root.

## Développement

```sh
npm ci
npm test                  # décodeurs (exemples officiels des constructeurs) et session
DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres \
  npm run test:integration  # boîtier simulé en TCP → position → alerte de zone
```
