#!/bin/sh
# Sauvegarde quotidienne de la base, puis essai de restauration.
# Tourne dans le conteneur « backup » ; résultats dans infra/backups/.
set -eu

backup_once() {
  stamp=$(date +%Y%m%d-%H%M)
  file="/backups/traccar-$stamp.dump"
  pg_dump --format=custom --file="$file.tmp"
  mv "$file.tmp" "$file"
  echo "$(date -Iseconds) sauvegarde $file ($(du -h "$file" | cut -f1))"
  # Une sauvegarde jamais relue ne vaut rien : on la restaure aussitôt.
  if sh /scripts/restore-test.sh "$file" >/backups/last-restore-test.txt 2>&1; then
    echo "$(date -Iseconds) restauration OK" | tee -a /backups/last-restore-test.txt
  else
    echo "$(date -Iseconds) ÉCHEC de la restauration, voir last-restore-test.txt"
  fi
  find /backups -name 'traccar-*.dump' -mtime +"$BACKUP_KEEP_DAYS" -delete
}

# BACKUP_NOW=1 : une sauvegarde tout de suite (essai ou avant une mise à jour).
if [ "${BACKUP_NOW:-0}" = "1" ]; then
  backup_once
  exit 0
fi

echo "Sauvegarde chaque jour à ${BACKUP_HOUR}h (heure de Dakar), gardée ${BACKUP_KEEP_DAYS} jours."
while true; do
  if [ "$(date +%H)" = "$BACKUP_HOUR" ] && [ "$(cat /tmp/last 2>/dev/null)" != "$(date +%F)" ]; then
    backup_once || echo "$(date -Iseconds) ÉCHEC de la sauvegarde"
    date +%F >/tmp/last
  fi
  sleep 300
done
