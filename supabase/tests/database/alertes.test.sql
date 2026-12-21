-- Prouve que la base crée les bonnes alertes, une seule fois.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000c1', '221770000003');
insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('20000000-0000-4000-8000-0000000000c1', 'Pirogue', 'boat', 'phone',
   'topp-gaal-1', '00000000-0000-4000-8000-0000000000c1'),
  ('20000000-0000-4000-8000-0000000000c2', 'Moto', 'moto', 'phone',
   'topp-moto-1', '00000000-0000-4000-8000-0000000000c1');

-- Zone de 1 km autour du port de Kayar.
insert into public.geofences (tracker_id, center, radius_m) values
  ('20000000-0000-4000-8000-0000000000c1', 'SRID=4326;POINT(-17.12 14.918)', 1000);

create function pg_temp.position(minutes int, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values ('20000000-0000-4000-8000-0000000000c1',
          now() - make_interval(mins => 60 - minutes),
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.exits() returns int language sql as $$
  select count(*)::int from public.alerts
  where tracker_id = '20000000-0000-4000-8000-0000000000c1' and kind = 'left_zone';
$$;

select pg_temp.position(1, -17.12, 14.918);
select is(pg_temp.exits(), 0, 'aucune alerte dans la zone');

select pg_temp.position(2, -17.2, 14.95);
select is(pg_temp.exits(), 1, 'une alerte à la sortie de zone');

select pg_temp.position(3, -17.3, 14.96);
select is(pg_temp.exits(), 1, 'pas de nouvelle alerte tant qu’il reste dehors');

-- Une position ancienne, reçue en retard, ne compte pas.
select pg_temp.position(0, -17.12, 14.918);
select is(
  (select is_violated from public.geofences
   where tracker_id = '20000000-0000-4000-8000-0000000000c1'),
  true, 'une position en retard ne fait pas croire au retour'
);

select pg_temp.position(4, -17.121, 14.918);
select pg_temp.position(5, -17.25, 14.95);
select is(pg_temp.exits(), 2, 'nouvelle sortie après un retour : nouvelle alerte');

-- Retour prévu dépassé, pirogue toujours au large.
update public.trackers set return_by = now() - interval '1 minute'
where id = '20000000-0000-4000-8000-0000000000c1';
select is(private.check_returns(), 1, 'alerte de non-retour à l’heure prévue');
select is(private.check_returns(), 0, 'une seule alerte de non-retour');

-- Pirogue rentrée au port à l'heure : aucune alerte.
select pg_temp.position(6, -17.12, 14.918);
update public.trackers set return_by = now() - interval '1 minute', return_alerted = false
where id = '20000000-0000-4000-8000-0000000000c1';
select is(private.check_returns(), 0, 'pas d’alerte si elle est rentrée');

-- Sans zone et sans position : on alerte quand même.
update public.trackers set return_by = now() - interval '1 minute'
where id = '20000000-0000-4000-8000-0000000000c2';
select is(private.check_returns(), 1, 'sans zone, le retard est signalé');

select * from finish();
rollback;
