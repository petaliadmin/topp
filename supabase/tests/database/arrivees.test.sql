-- Prouve l'alerte d'arrivée : seulement si demandée, après confirmation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000d9', '221770000013');
insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('20000000-0000-4000-8000-0000000000d9', 'Awa', 'person', 'phone',
   'topp-awa', '00000000-0000-4000-8000-0000000000d9');
-- L'école, avec arrivée ; la maison, sans.
insert into public.geofences (tracker_id, name, kind, center, radius_m, confirmations, notify_arrival) values
  ('20000000-0000-4000-8000-0000000000d9', 'École', 'allowed', 'SRID=4326;POINT(-17.45 14.70)', 150, 2, true),
  ('20000000-0000-4000-8000-0000000000d9', 'Maison', 'allowed', 'SRID=4326;POINT(-17.46 14.71)', 150, 2, false);

create function pg_temp.at(minutes int, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values ('20000000-0000-4000-8000-0000000000d9', now() - make_interval(mins => 120 - minutes),
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.count(k text, zone text) returns int language sql as $$
  select count(*)::int from public.alerts
  where kind::text = k and details->>'zone_name' = zone
    and tracker_id = '20000000-0000-4000-8000-0000000000d9';
$$;

-- À la maison, puis en route (hors des deux zones), puis à l'école.
select pg_temp.at(0, -17.46, 14.71);
select pg_temp.at(1, -17.46, 14.71);
select pg_temp.at(10, -17.455, 14.705);
select pg_temp.at(11, -17.455, 14.705);
select is(pg_temp.count('left_zone', 'Maison'), 1, 'partie de la maison');
select pg_temp.at(20, -17.45, 14.70);
select is(pg_temp.count('arrived', 'École'), 0, 'un point à l’école : on attend');
select pg_temp.at(21, -17.4501, 14.7001);
select is(pg_temp.count('arrived', 'École'), 1, 'arrivée à l’école');

-- Retour à la maison : pas d'alerte d'arrivée demandée.
select pg_temp.at(60, -17.46, 14.71);
select pg_temp.at(61, -17.46, 14.71);
select is(pg_temp.count('arrived', 'Maison'), 0, 'pas d’arrivée là où on ne l’a pas demandée');

select * from finish();
rollback;
