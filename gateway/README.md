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
Teltonika ────TCP 5027──┤
Coban GPS103 ─TCP 5001──┘     (ce dossier)        └─ application (synchro)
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
| GPS103 | 5001 | Coban TK103 / TK303 et clones | IMEI |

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

Ouvrez ensuite les ports 5023, 5013, 5015, 5027 et 5001 en TCP dans le pare-feu du
serveur. Le port 8080 reste fermé à l'extérieur.

Pour `DATABASE_URL`, choisissez de préférence l'adresse du **pooler en mode
session** de Supabase (port 5432 de `pooler.supabase.com`). Elle passe en IPv4,
ce que tous les hébergeurs ne savent pas faire avec l'adresse directe.

## Régler un boîtier

L'application s'en charge. À l'ajout d'un boîtier, ou depuis sa fiche
(« Régler le boîtier par SMS »), elle prépare chaque SMS : APN de
l'opérateur, adresse du serveur, heure UTC, fréquence d'envoi et nouveau mot
de passe. Elle les ouvre dans l'application SMS, puis indique quand le
boîtier se connecte. Le serveur est celui de la variable `GPS_SERVER_HOST`,
définie à la compilation de l'application.

La passerelle note la dernière connexion d'un boîtier dans
`trackers.device_seen_at`, au plus toutes les 5 minutes. L'application peut
ainsi distinguer « boîtier connecté, en attente du GPS » de « boîtier muet ».

## Variables

| Variable | Défaut | Rôle |
|---|---|---|
| `DATABASE_URL` | — | Adresse Postgres (obligatoire, secrète) |
| `PORT_GT06`, `PORT_H02`, `PORT_JT808`, `PORT_TELTONIKA`, `PORT_GPS103` | 5023, 5013, 5015, 5027, 5001 | Ports d'écoute |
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
