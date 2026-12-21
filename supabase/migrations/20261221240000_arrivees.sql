-- Topp : alerte « arrivé » à l'entrée d'une zone autorisée (maison, école,
-- quai), en plus de l'alerte de sortie. Utile surtout en famille et en mer.

alter type public.alert_kind add value if not exists 'arrived';

alter table public.geofences
  add column notify_arrival boolean not null default false;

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
           active_from, active_until, notify_arrival
    from public.geofences
    where tracker_id = new.tracker_id and is_active
    order by id
    for update
  loop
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
    elsif zone.kind = 'allowed' and zone.notify_arrival then
      -- Revenu dans une zone autorisée : « arrivé à l'école ».
      insert into public.alerts (tracker_id, kind, occurred_at, location, details)
      values (new.tracker_id, 'arrived', new.recorded_at, new.location,
              jsonb_strip_nulls(jsonb_build_object('zone_id', zone.id, 'zone_name', zone.name)));
    end if;
  end loop;
  return null;
end;
$$;

revoke all on function private.check_geofence() from public;
