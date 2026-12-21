-- Prouve l'alerte d'immobilité, et la lecture du carnet et des points d'eau.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000c7', '221770000011'),
  ('00000000-0000-4000-8000-0000000000c8', '221770000012');
insert into public.trackers (id, name, type, protocol, identifier, created_by, still_minutes) values
  ('20000000-0000-4000-8000-0000000000c7', 'Vache Ndaga', 'animal', 'phone',
   'topp-sante-1', '00000000-0000-4000-8000-0000000000c7', 180);

create function pg_temp.at(stamp text, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values ('20000000-0000-4000-8000-0000000000c7', stamp::timestamptz,
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.still() returns int language sql as $$
  select count(*)::int from public.alerts where kind = 'immobile';
$$;

-- La nuit, immobile 10 h : normal.
select pg_temp.at('2026-12-19 20:00+00', -15.4, 15.34);
select pg_temp.at('2026-12-20 05:30+00', -15.4, 15.34);
select is(pg_temp.still(), 0, 'la nuit, le repos ne compte pas');

-- Le jour : elle broute et bouge, puis ne bouge plus de 9 h à 12 h 30.
select pg_temp.at('2026-12-20 08:00+00', -15.400, 15.340);
select pg_temp.at('2026-12-20 08:30+00', -15.395, 15.341);
select pg_temp.at('2026-12-20 09:00+00', -15.390, 15.342);
select pg_temp.at('2026-12-20 10:00+00', -15.3901, 15.3421);
select pg_temp.at('2026-12-20 11:30+00', -15.3902, 15.3420);
select is(pg_temp.still(), 0, '2 h 30 sans bouger : on attend');
select pg_temp.at('2026-12-20 12:05+00', -15.3901, 15.3420);
select is(pg_temp.still(), 1, '3 h sans bouger en journée : alerte');
select pg_temp.at('2026-12-20 13:00+00', -15.3901, 15.3420);
select is(pg_temp.still(), 1, 'une seule alerte');
select pg_temp.at('2026-12-20 14:00+00', -15.380, 15.350);
select is(
  (select still_alerted from public.trackers where id = '20000000-0000-4000-8000-0000000000c7'),
  false, 'elle repart : réarmée'
);

-- Carnet et points d'eau : lecture réservée.
insert into public.herds (id, owner_id, name, head_count) values
  ('30000000-0000-4000-8000-0000000000c7', '00000000-0000-4000-8000-0000000000c7', 'Samba', 40);
insert into public.herd_care (herd_id, kind, label, done_on, next_due, created_by) values
  ('30000000-0000-4000-8000-0000000000c7', 'vaccination', 'PPCB', '2026-06-01', '2027-06-01',
   '00000000-0000-4000-8000-0000000000c7');
insert into public.water_points (created_by, kind, name, location, shared) values
  ('00000000-0000-4000-8000-0000000000c7', 'forage', 'Forage de Dahra', 'SRID=4326;POINT(-15.47 15.35)', true),
  ('00000000-0000-4000-8000-0000000000c7', 'mare', 'Mare privée', 'SRID=4326;POINT(-15.40 15.34)', false);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000c8"}';
select is((select count(*)::int from public.herd_care), 0, 'un inconnu ne lit pas le carnet');
select is((select name from public.water_points), 'Forage de Dahra', 'il voit seulement les points partagés');
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000c7"}';
select is((select count(*)::int from public.herd_care), 1, 'le propriétaire lit son carnet');
select is((select count(*)::int from public.water_points), 2, 'et tous ses points d’eau');
reset role;

select * from finish();
rollback;
