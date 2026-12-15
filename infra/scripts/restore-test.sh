#!/bin/sh
# Restaure une sauvegarde dans une base à part et compare avec la vraie.
# Usage : sh /scripts/restore-test.sh /backups/traccar-AAAAMMJJ-HHMM.dump
set -eu
file="$1"
scratch=restore_test

psql -q -d postgres -c "DROP DATABASE IF EXISTS $scratch"
psql -q -d postgres -c "CREATE DATABASE $scratch"
trap 'psql -q -d postgres -c "DROP DATABASE IF EXISTS $scratch"' EXIT
pg_restore --no-owner --dbname="$scratch" "$file"

status=0
for table in tc_users tc_devices tc_positions; do
  live=$(psql -tA -c "SELECT count(*) FROM $table")
  restored=$(psql -tA -d "$scratch" -c "SELECT count(*) FROM $table")
  echo "$table : base $live, sauvegarde $restored"
  # La vraie base a pu recevoir des positions depuis : jamais moins, jamais vide.
  if [ "$restored" -gt "$live" ] || { [ "$live" -gt 0 ] && [ "$restored" -eq 0 ]; }; then
    status=1
  fi
done
exit $status
