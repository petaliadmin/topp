-- Prouve l'enclos de nuit et l'alerte de déplacement nocturne.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

-- Heures et dates (Dakar = UTC).
select ok(private.in_window('2026-12-21 21:00+00', '20:00', '06:00'), '21 h : nuit');
select ok(private.in_window('2026-12-22 05:59+00', '20:00', '06:00'), '5 h 59 : encore la nuit');
select ok(not private.in_window('2026-12-22 06:00+00', '20:00', '06:00'), '6 h : jour');
select ok(not private.in_window('2026-12-21 13:00+00', '20:00', '06:00'), '13 h : jour');
select is(private.night_of('2026-12-22 03:00+00', '20:00'), '2026-12-21'::date,
  '3 h du matin appartient à la nuit de la veille');

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000e1', '221770000005');
insert into public.trackers (id, name, type, protocol, identifier, created_by,
                             night_from, night_until, night_move_m) values
  ('20000000-0000-4000-8000-0000000000e1', 'Vache Ndaga', 'animal', 'phone',
   'topp-nag-2', '00000000-0000-4000-8000-0000000000e1', '20:00', '06:00', 300);

-- Enclos d'environ 110 m de côté, actif la nuit seulement.
insert into public.geofences (tracker_id, name, kind, area, confirmations,
                              active_from, active_until) values
  ('20000000-0000-4000-8000-0000000000e1', 'Enclos', 'allowed',
   'SRID=4326;POLYGON((-15.400 15.340, -15.399 15.340, -15.399 15.341, -15.400 15.341, -15.400 15.340))',
   2, '20:00', '06:00');

-- Positions datées à une heure de Dakar précise, la nuit du 20 décembre.
create function pg_temp.at(stamp text, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values ('20000000-0000-4000-8000-0000000000e1', stamp::timestamptz,
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.count(k text) returns int language sql as $$
  select count(*)::int from public.alerts
  where tracker_id = '20000000-0000-4000-8000-0000000000e1' and kind::text = k;
$$;

-- L'après-midi, la vache pâture loin de l'enclos : pas d'alerte, c'est le jour.
select pg_temp.at('2026-12-20 15:00+00', -15.390, 15.345);
select pg_temp.at('2026-12-20 15:10+00', -15.389, 15.346);
select is(pg_temp.count('left_zone'), 0, 'de jour, l’enclos ne compte pas');

-- 20 h passées, elle n'est pas rentrée : alerte après deux positions.
select pg_temp.at('2026-12-20 20:05+00', -15.389, 15.346);
select pg_temp.at('2026-12-20 20:10+00', -15.389, 15.346);
select is(pg_temp.count('left_zone'), 1, 'pas rentrée à l’enclos à la nuit : alerte');

-- Elle rentre ; c'est le point de repos de la nuit.
select pg_temp.at('2026-12-20 21:00+00', -15.3995, 15.3405);
select pg_temp.at('2026-12-20 21:10+00', -15.3995, 15.3405);
select pg_temp.at('2026-12-20 21:20+00', -15.3995, 15.3405);
select is(pg_temp.count('night_movement'), 0, 'rentrer à l’enclos n’est pas un vol');

-- À 2 h du matin, elle part à 1 km : vol probable.
select pg_temp.at('2026-12-21 02:00+00', -15.391, 15.345);
select is(pg_temp.count('night_movement'), 0, 'un seul point loin : on attend');
select pg_temp.at('2026-12-21 02:05+00', -15.390, 15.346);
select is(pg_temp.count('night_movement'), 1, 'deux points loin la nuit : alerte de déplacement');
select pg_temp.at('2026-12-21 02:10+00', -15.380, 15.350);
select is(pg_temp.count('night_movement'), 1, 'une seule alerte par nuit');

-- La nuit suivante repart de zéro.
select pg_temp.at('2026-12-21 20:30+00', -15.3995, 15.3405);
select is(
  (select night_alerted from public.trackers where id = '20000000-0000-4000-8000-0000000000e1'),
  false, 'nouvelle nuit, nouvelle surveillance'
);

select throws_ok(
  $$update public.trackers set night_move_m = null
    where id = '20000000-0000-4000-8000-0000000000e1'$$,
  '23514', null, 'heures et distance vont ensemble'
);

select * from finish();
rollback;
