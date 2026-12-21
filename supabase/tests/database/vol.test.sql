-- Prouve la détection de vol : vitesse, silence, batterie.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000f1', '221770000006');
insert into public.trackers (id, name, type, protocol, identifier, created_by,
                             speed_limit_kmh, silence_minutes, battery_min_pct) values
  ('20000000-0000-4000-8000-0000000000f1', 'Taureau', 'animal', 'gt06',
   '490154203237518', '00000000-0000-4000-8000-0000000000f1', 12, 120, 20);

create function pg_temp.at(minutes int, lng float8, lat float8,
                           speed real default 0, battery smallint default 80)
returns void language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, speed_kmh, battery, source)
  values ('20000000-0000-4000-8000-0000000000f1',
          now() - make_interval(mins => 300) + make_interval(mins => minutes),
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          speed, battery, 'device');
$$;
create function pg_temp.count(k text) returns int language sql as $$
  select count(*)::int from public.alerts
  where tracker_id = '20000000-0000-4000-8000-0000000000f1' and kind::text = k;
$$;

-- Il pâture : 300 m en 10 minutes, soit 1,8 km/h.
select pg_temp.at(0, -15.400, 15.340);
select pg_temp.at(10, -15.397, 15.340);
select pg_temp.at(20, -15.394, 15.340);
select is(pg_temp.count('speeding'), 0, 'au pas : rien');

-- Chargé dans une camionnette : 5 km en 5 minutes (60 km/h), sans vitesse
-- annoncée par le collier.
select pg_temp.at(25, -15.348, 15.340);
select is(pg_temp.count('speeding'), 0, 'un seul point rapide : on attend');
select pg_temp.at(30, -15.302, 15.340);
select is(pg_temp.count('speeding'), 1, 'deux points rapides : alerte, vitesse déduite du trajet');
select is(
  (select (details->>'speed_kmh')::int > 40 from public.alerts
   where kind = 'speeding' and tracker_id = '20000000-0000-4000-8000-0000000000f1'),
  true, 'l’alerte donne la vitesse'
);
select pg_temp.at(35, -15.256, 15.340);
select is(pg_temp.count('speeding'), 1, 'pas de répétition pendant le trajet');

-- Arrêté, puis repart en véhicule : nouvelle alerte.
select pg_temp.at(45, -15.256, 15.340);
select pg_temp.at(55, -15.256, 15.340);
select pg_temp.at(56, -15.250, 15.340, 70);
select pg_temp.at(57, -15.244, 15.340, 70);
select is(pg_temp.count('speeding'), 2, 'nouvelle course après un arrêt : nouvelle alerte');

-- Batterie : une alerte à 20 %, pas à 18 %, réarmée à 30 %.
select pg_temp.at(60, -15.244, 15.340, 0, 20::smallint);
select pg_temp.at(70, -15.244, 15.340, 0, 18::smallint);
select is(pg_temp.count('low_battery'), 1, 'batterie faible : une seule alerte');
select pg_temp.at(80, -15.244, 15.340, 0, 30::smallint);
select pg_temp.at(90, -15.244, 15.340, 0, 19::smallint);
select is(pg_temp.count('low_battery'), 2, 'rechargée puis de nouveau faible : nouvelle alerte');

-- Silence : dernière position il y a 3 h 30 > 2 h.
select is(private.check_silence(), 1, 'collier muet depuis trop longtemps : alerte');
select is(private.check_silence(), 0, 'une seule alerte de silence');
select pg_temp.at(299, -15.244, 15.340);
select is(
  (select silence_alerted from public.trackers where id = '20000000-0000-4000-8000-0000000000f1'),
  false, 'le collier reparle : l’alerte se réarme'
);

select * from finish();
rollback;
