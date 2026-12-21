-- Prouve les zones dessinées : confirmation sur deux positions, zones
-- interdites, plusieurs zones indépendantes sur un même troupeau.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000d1', '221770000004');
insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('20000000-0000-4000-8000-0000000000d1', 'Troupeau', 'cattle', 'phone',
   'topp-nag-1', '00000000-0000-4000-8000-0000000000d1');

-- Pâturage : carré d'environ 1,1 km de côté près de Dahra.
insert into public.geofences (tracker_id, name, kind, area, confirmations) values
  ('20000000-0000-4000-8000-0000000000d1', 'Pâturage', 'allowed',
   'SRID=4326;POLYGON((-15.40 15.34, -15.39 15.34, -15.39 15.35, -15.40 15.35, -15.40 15.34))', 2);
-- Champ d'arachide, collé au pâturage côté est.
insert into public.geofences (tracker_id, name, kind, area, confirmations) values
  ('20000000-0000-4000-8000-0000000000d1', 'Champ de Modou', 'forbidden',
   'SRID=4326;POLYGON((-15.389 15.341, -15.384 15.341, -15.384 15.346, -15.389 15.346, -15.389 15.341))', 2);

create function pg_temp.position(minutes int, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values ('20000000-0000-4000-8000-0000000000d1',
          now() - make_interval(mins => 60 - minutes),
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.count(k text) returns int language sql as $$
  select count(*)::int from public.alerts
  where tracker_id = '20000000-0000-4000-8000-0000000000d1' and kind::text = k;
$$;

select pg_temp.position(1, -15.395, 15.345);
select is(pg_temp.count('left_zone') + pg_temp.count('entered_zone'), 0,
  'au milieu du pâturage : rien');

-- Un seul point dehors (saut du GPS) puis retour : aucune alerte.
select pg_temp.position(2, -15.401, 15.345);
select is(pg_temp.count('left_zone'), 0, 'un seul point dehors ne suffit pas');
select pg_temp.position(3, -15.395, 15.345);
select is(
  (select streak from public.geofences where name = 'Pâturage'), 0::smallint,
  'le retour efface le point isolé'
);

-- Deux points dans le champ : il est hors du pâturage ET dans le champ.
select pg_temp.position(4, -15.387, 15.343);
select is(pg_temp.count('entered_zone'), 0, 'premier point dans le champ : on attend');
select pg_temp.position(5, -15.386, 15.344);
select is(pg_temp.count('entered_zone'), 1, 'deuxième point : alerte d’entrée dans le champ');
select is(pg_temp.count('left_zone'), 1, 'et alerte de sortie du pâturage');
select is(
  (select details->>'zone_name' from public.alerts
   where kind = 'entered_zone'
     and tracker_id = '20000000-0000-4000-8000-0000000000d1'),
  'Champ de Modou', 'l’alerte nomme la zone'
);

select pg_temp.position(6, -15.385, 15.345);
select is(pg_temp.count('entered_zone'), 1, 'pas de répétition tant qu’il y reste');

-- Une seule zone principale par traceur (ancienne API).
insert into public.geofences (tracker_id, center, radius_m, is_primary) values
  ('20000000-0000-4000-8000-0000000000d1', 'SRID=4326;POINT(-15.395 15.345)', 500, true);
select throws_ok(
  $$insert into public.geofences (tracker_id, center, radius_m, is_primary) values
    ('20000000-0000-4000-8000-0000000000d1', 'SRID=4326;POINT(-15.395 15.345)', 900, true)$$,
  '23505', null, 'une seule zone principale par traceur'
);

select * from finish();
rollback;
