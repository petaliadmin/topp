-- Topp : plusieurs zones par traceur, dessinées ou circulaires, autorisées
-- (alerte à la sortie) ou interdites (alerte à l'entrée).
--
-- Une zone ne change d'état qu'après `confirmations` positions de suite du
-- même côté : un saut du GPS de 30 à 50 m ne réveille plus personne.

create type public.zone_kind as enum ('allowed', 'forbidden');
alter type public.alert_kind add value if not exists 'entered_zone';

alter table public.geofences
  alter column center drop not null,
  alter column radius_m drop not null,
  add column area extensions.geography (polygon, 4326),
  add column name text check (char_length(name) between 1 and 40),
  add column kind public.zone_kind not null default 'allowed',
  add column is_primary boolean not null default false,
  add column confirmations smallint not null default 1
    check (confirmations between 1 and 5),
  add column streak smallint not null default 0;

alter table public.geofences rename column is_outside to is_violated;

alter table public.geofences add constraint geofences_shape check (
  (area is not null and center is null and radius_m is null)
  or (area is null and center is not null and radius_m is not null)
);

-- Les zones existantes sont les zones « principales » de l'ancienne API,
-- qui continue de fonctionner sur elles.
update public.geofences set is_primary = true;
drop index public.geofences_one_per_tracker;
create unique index geofences_one_primary on public.geofences (tracker_id)
  where is_primary;

create function private.zone_contains(
  area extensions.geography,
  center extensions.geography,
  radius_m integer,
  point extensions.geography
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when area is not null then extensions.st_covers(area, point)
    else extensions.st_dwithin(center, point, radius_m)
  end;
$$;

create or replace function private.check_geofence()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  zone record;
  violating boolean;
begin
  for zone in
    select id, name, kind, area, center, radius_m, is_violated, confirmations, streak
    from public.geofences
    where tracker_id = new.tracker_id and is_active
    order by id
    for update
  loop
    violating := private.zone_contains(zone.area, zone.center, zone.radius_m, new.location);
    if zone.kind = 'allowed' then
      violating := not violating;
    end if;

    if violating = zone.is_violated then
      if zone.streak <> 0 then
        update public.geofences set streak = 0 where id = zone.id;
      end if;
      continue;
    end if;

    if zone.streak + 1 < zone.confirmations then
      update public.geofences set streak = zone.streak + 1 where id = zone.id;
      continue;
    end if;

    update public.geofences set is_violated = violating, streak = 0 where id = zone.id;
    if violating then
      insert into public.alerts (tracker_id, kind, occurred_at, location, details)
      values (
        new.tracker_id,
        case zone.kind when 'allowed' then 'left_zone' else 'entered_zone' end::public.alert_kind,
        new.recorded_at,
        new.location,
        jsonb_strip_nulls(jsonb_build_object(
          'zone_id', zone.id, 'zone_name', zone.name, 'radius_m', zone.radius_m
        ))
      );
    end if;
  end loop;
  return null;
end;
$$;

-- « Rentré » veut dire : dans au moins une zone autorisée active.
create or replace function private.check_returns()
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
           not exists (
             select 1 from public.geofences g
             where g.tracker_id = t.id and g.is_active
               and g.kind = 'allowed' and not g.is_violated
           ) as missing
    from public.trackers t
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

revoke all on function private.zone_contains(
  extensions.geography, extensions.geography, integer, extensions.geography
) from public;
revoke all on function private.check_geofence() from public;
revoke all on function private.check_returns() from public;
