-- Topp : détection de vol. Vitesse anormale, collier silencieux, batterie
-- faible. Chaque alerte part une fois, puis se réarme quand tout redevient
-- normal.

alter type public.alert_kind add value if not exists 'speeding';
alter type public.alert_kind add value if not exists 'silent';
alter type public.alert_kind add value if not exists 'low_battery';

alter table public.trackers
  -- Au-delà, l'animal est dans un véhicule (12 km/h pour un bovin).
  add column speed_limit_kmh integer check (speed_limit_kmh between 5 and 200),
  add column speed_streak smallint not null default 0,
  add column speed_alerted boolean not null default false,
  -- Sans position depuis ce délai : collier arraché, cassé ou vide.
  add column silence_minutes integer check (silence_minutes between 30 and 2880),
  add column silence_alerted boolean not null default false,
  add column battery_min_pct integer check (battery_min_pct between 5 and 50),
  add column battery_alerted boolean not null default false;

create function private.check_theft()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  t record;
  seconds double precision;
  speed double precision := new.speed_kmh;
begin
  select speed_limit_kmh, speed_streak, speed_alerted, silence_alerted,
         battery_min_pct, battery_alerted
  into t
  from public.trackers
  where id = new.tracker_id
    and (speed_limit_kmh is not null or silence_alerted or battery_min_pct is not null)
  for update;
  if not found then
    return null;
  end if;

  -- Une position arrive : le collier n'est plus silencieux.
  if t.silence_alerted then
    update public.trackers set silence_alerted = false where id = new.tracker_id;
  end if;

  -- Vitesse annoncée par l'appareil, ou déduite du trajet depuis la
  -- position précédente (un collier bon marché ne donne pas toujours la
  -- sienne). Sous 20 s, le bruit du GPS fausserait le calcul.
  if tg_op = 'UPDATE' then
    seconds := extract(epoch from new.recorded_at - old.recorded_at);
    if seconds between 20 and 1800 then
      speed := greatest(
        speed, extensions.st_distance(old.location, new.location) / seconds * 3.6
      );
    end if;
  end if;

  if t.speed_limit_kmh is not null then
    if speed > t.speed_limit_kmh then
      if not t.speed_alerted then
        if t.speed_streak + 1 >= 2 then
          update public.trackers set speed_streak = 0, speed_alerted = true
            where id = new.tracker_id;
          insert into public.alerts (tracker_id, kind, occurred_at, location, details)
          values (new.tracker_id, 'speeding', new.recorded_at, new.location,
                  jsonb_build_object('speed_kmh', round(speed)::int,
                                     'limit_kmh', t.speed_limit_kmh));
        else
          update public.trackers set speed_streak = t.speed_streak + 1
            where id = new.tracker_id;
        end if;
      end if;
    elsif t.speed_streak <> 0 or t.speed_alerted then
      -- Revenu à l'allure normale : l'alerte se réarme.
      update public.trackers set speed_streak = 0, speed_alerted = false
        where id = new.tracker_id;
    end if;
  end if;

  if t.battery_min_pct is not null and new.battery is not null then
    if new.battery <= t.battery_min_pct and not t.battery_alerted then
      update public.trackers set battery_alerted = true where id = new.tracker_id;
      insert into public.alerts (tracker_id, kind, occurred_at, location, details)
      values (new.tracker_id, 'low_battery', new.recorded_at, new.location,
              jsonb_build_object('battery', new.battery));
    elsif new.battery >= t.battery_min_pct + 10 and t.battery_alerted then
      update public.trackers set battery_alerted = false where id = new.tracker_id;
    end if;
  end if;
  return null;
end;
$$;

create trigger on_last_position_theft
after insert or update on public.last_positions
for each row execute function private.check_theft();

-- Appelée toutes les 10 minutes : colliers muets depuis trop longtemps.
create function private.check_silence()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  created integer;
begin
  with due as (
    select t.id, lp.location, lp.recorded_at
    from public.trackers t
    join public.last_positions lp on lp.tracker_id = t.id
    where t.silence_minutes is not null and not t.silence_alerted
      and lp.recorded_at < now() - make_interval(mins => t.silence_minutes)
    for update of t
  ), alerted as (
    insert into public.alerts (tracker_id, kind, location, details)
    select id, 'silent', location,
           jsonb_build_object('last_seen', recorded_at)
    from due
    returning 1
  ), done as (
    update public.trackers set silence_alerted = true
    where id in (select id from due)
    returning 1
  )
  select count(*) into created from alerted;
  return created;
end;
$$;

revoke all on function private.check_theft() from public;
revoke all on function private.check_silence() from public;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('topp-silence', '*/10 * * * *', 'select private.check_silence()');
  end if;
end;
$$;
