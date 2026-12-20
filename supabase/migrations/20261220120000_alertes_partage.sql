-- Topp : zones et alertes calculées par la base, retour des pirogues.
--
-- Les alertes naissent ici, quelle que soit l'origine de la position
-- (téléphone, boîtier GPS, SMS) : l'application peut être fermée.

-- Une zone par traceur. is_outside retient l'état connu pour n'alerter
-- qu'à la sortie, pas à chaque position hors zone.
alter table public.geofences
  add column is_outside boolean not null default false;
create unique index geofences_one_per_tracker on public.geofences (tracker_id);

-- Heure de retour prévue (pirogue, livreur…) et alerte déjà envoyée.
alter table public.trackers
  add column return_by timestamptz,
  add column return_alerted boolean not null default false;

create function private.check_geofence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  zone record;
  outside boolean;
begin
  select id, center, radius_m, is_outside into zone
  from public.geofences
  where tracker_id = new.tracker_id and is_active
  for update;
  if not found then
    return null;
  end if;

  outside := not extensions.st_dwithin(zone.center, new.location, zone.radius_m);
  if outside and not zone.is_outside then
    insert into public.alerts (tracker_id, kind, occurred_at, location, details)
    values (new.tracker_id, 'left_zone', new.recorded_at, new.location,
            jsonb_build_object('radius_m', zone.radius_m));
  end if;
  if outside is distinct from zone.is_outside then
    update public.geofences set is_outside = outside where id = zone.id;
  end if;
  return null;
end;
$$;

-- last_positions ne change que pour une position plus récente : une
-- position arrivée en retard ne déclenche rien.
create trigger on_last_position_changed
after insert or update on public.last_positions
for each row execute function private.check_geofence();

-- À l'heure prévue, alerte si le traceur n'est pas dans sa zone (le port),
-- ou s'il n'a pas de zone. Une seule alerte par heure de retour.
create function private.check_returns()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  created integer;
begin
  with due as (
    select t.id, lp.location,
           (g.id is null or not g.is_active or g.is_outside) as missing
    from public.trackers t
    left join public.geofences g on g.tracker_id = t.id
    left join public.last_positions lp on lp.tracker_id = t.id
    where t.return_by <= now() and not t.return_alerted
    for update of t
  ), alerted as (
    insert into public.alerts (tracker_id, kind, location, details)
    select id, 'not_returned', location, '{}'::jsonb from due where missing
    returning 1
  ), done as (
    update public.trackers set return_alerted = true
    where id in (select id from due)
    returning 1
  )
  select count(*) into created from alerted;
  return created;
end;
$$;

revoke all on function private.check_geofence() from public;
revoke all on function private.check_returns() from public;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'topp-retours',
      '*/5 * * * *',
      'select private.check_returns()'
    );
  end if;
end;
$$;
