-- Topp : enclos de nuit et surveillance des déplacements nocturnes.
--
-- Les heures sont celles du Sénégal (Africa/Dakar, UTC sans heure d'été).
-- Une plage peut passer minuit : 20:00 → 06:00.

alter type public.alert_kind add value if not exists 'night_movement';

-- Zone active seulement à certaines heures (l'enclos, la nuit).
alter table public.geofences
  add column active_from time,
  add column active_until time,
  add constraint geofences_schedule check (
    (active_from is null) = (active_until is null)
    and (active_from is null or active_from <> active_until)
  );

-- Surveillance de nuit : au-delà de night_move_m depuis la position du
-- début de nuit, sur deux positions de suite, alerte (une par nuit).
alter table public.trackers
  add column night_from time,
  add column night_until time,
  add column night_move_m integer check (night_move_m between 100 and 5000),
  add column night_anchor extensions.geography (point, 4326),
  add column night_of date,
  add column night_streak smallint not null default 0,
  add column night_alerted boolean not null default false,
  add constraint trackers_night check (
    (night_from is null) = (night_until is null)
    and (night_from is null) = (night_move_m is null)
    and (night_from is null or night_from <> night_until)
  );

-- Vrai si l'heure locale `at` tombe dans [from, until[, même à cheval sur
-- minuit.
create function private.in_window(at timestamptz, from_t time, until_t time)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when from_t is null then true
    when from_t < until_t then
      (at at time zone 'Africa/Dakar')::time >= from_t
      and (at at time zone 'Africa/Dakar')::time < until_t
    else
      (at at time zone 'Africa/Dakar')::time >= from_t
      or (at at time zone 'Africa/Dakar')::time < until_t
  end;
$$;

-- Date de la nuit en cours : une nuit commencée le 21 à 20 h reste « la
-- nuit du 21 » jusqu'au 22 à 6 h.
create function private.night_of(at timestamptz, from_t time)
returns date
language sql
immutable
set search_path = ''
as $$
  select case
    when (at at time zone 'Africa/Dakar')::time >= from_t
      then (at at time zone 'Africa/Dakar')::date
    else (at at time zone 'Africa/Dakar')::date - 1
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
    select id, name, kind, area, center, radius_m, is_violated, confirmations, streak,
           active_from, active_until
    from public.geofences
    where tracker_id = new.tracker_id and is_active
    order by id
    for update
  loop
    -- Hors de ses heures, une zone dort : à son réveil, elle repart d'un
    -- état « tout va bien », si bien qu'un animal resté dehors au début
    -- de la nuit déclenche bien l'alerte.
    if not private.in_window(new.recorded_at, zone.active_from, zone.active_until) then
      if zone.is_violated or zone.streak <> 0 then
        update public.geofences set is_violated = false, streak = 0 where id = zone.id;
      end if;
      continue;
    end if;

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

-- Vrai si le point est dans une zone autorisée à horaire (l'enclos), active
-- à ce moment.
create function private.in_night_pen(
  tracker uuid, at timestamptz, point extensions.geography
)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.geofences g
    where g.tracker_id = tracker and g.is_active and g.kind = 'allowed'
      and g.active_from is not null
      and private.in_window(at, g.active_from, g.active_until)
      and private.zone_contains(g.area, g.center, g.radius_m, point)
  );
$$;

create function private.check_night()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  t record;
  tonight date;
  moved double precision;
begin
  select night_from, night_until, night_move_m, night_anchor, night_of,
         night_streak, night_alerted
  into t
  from public.trackers
  where id = new.tracker_id and night_from is not null
  for update;
  if not found then
    return null;
  end if;

  if not private.in_window(new.recorded_at, t.night_from, t.night_until) then
    return null;
  end if;

  tonight := private.night_of(new.recorded_at, t.night_from);
  -- Première position de la nuit : c'est le point de repos.
  if t.night_of is distinct from tonight or t.night_anchor is null then
    update public.trackers
      set night_anchor = new.location, night_of = tonight,
          night_streak = 0, night_alerted = false
      where id = new.tracker_id;
    return null;
  end if;

  if t.night_alerted then
    return null;
  end if;

  -- Rentrer à l'enclos n'est pas un vol : quand l'animal y entre, c'est là
  -- que se place le point de repos.
  if private.in_night_pen(new.tracker_id, new.recorded_at, new.location)
     and not private.in_night_pen(new.tracker_id, new.recorded_at, t.night_anchor) then
    update public.trackers
      set night_anchor = new.location, night_streak = 0
      where id = new.tracker_id;
    return null;
  end if;

  moved := extensions.st_distance(t.night_anchor, new.location);
  if moved <= t.night_move_m then
    if t.night_streak <> 0 then
      update public.trackers set night_streak = 0 where id = new.tracker_id;
    end if;
    return null;
  end if;

  if t.night_streak + 1 < 2 then
    update public.trackers set night_streak = t.night_streak + 1 where id = new.tracker_id;
    return null;
  end if;

  update public.trackers set night_streak = 0, night_alerted = true where id = new.tracker_id;
  insert into public.alerts (tracker_id, kind, occurred_at, location, details)
  values (new.tracker_id, 'night_movement', new.recorded_at, new.location,
          jsonb_build_object('moved_m', round(moved)::int));
  return null;
end;
$$;

create trigger on_last_position_night
after insert or update on public.last_positions
for each row execute function private.check_night();

revoke all on function private.in_window(timestamptz, time, time) from public;
revoke all on function private.night_of(timestamptz, time) from public;
revoke all on function private.check_geofence() from public;
revoke all on function private.check_night() from public;
revoke all on function private.in_night_pen(uuid, timestamptz, extensions.geography) from public;
