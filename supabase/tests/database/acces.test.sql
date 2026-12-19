-- Prouve qu'un utilisateur ne voit que ses traceurs et ne peut rien écrire.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-00000000000a', '221770000001'),
  ('00000000-0000-4000-8000-00000000000b', '221770000002');

select is(
  (select count(*)::int from public.profiles), 2,
  'un profil est créé pour chaque compte'
);

insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('10000000-0000-4000-8000-00000000000a', 'Moto de Awa', 'moto', 'phone',
   'topp-awa-1', '00000000-0000-4000-8000-00000000000a'),
  ('10000000-0000-4000-8000-00000000000b', 'Camion de Bara', 'truck', 'gt06',
   '490154203237518', '00000000-0000-4000-8000-00000000000b');

select is(
  (select role::text from public.tracker_members
   where tracker_id = '10000000-0000-4000-8000-00000000000a'),
  'owner', 'le créateur devient propriétaire'
);

insert into public.positions (tracker_id, recorded_at, location, speed_kmh, source)
values
  ('10000000-0000-4000-8000-00000000000a', now() - interval '2 minutes',
   'SRID=4326;POINT(-16.926 14.791)', 40, 'phone'),
  ('10000000-0000-4000-8000-00000000000a', now() - interval '5 minutes',
   'SRID=4326;POINT(-16.9 14.7)', 30, 'phone'),
  ('10000000-0000-4000-8000-00000000000b', now(),
   'SRID=4326;POINT(-17.44 14.69)', 0, 'device');

select is(
  (select speed_kmh from public.last_positions
   where tracker_id = '10000000-0000-4000-8000-00000000000a'),
  40::real, 'une position ancienne arrivée en retard ne remplace pas la récente'
);

select throws_ok(
  $$insert into public.positions (tracker_id, recorded_at, location, source)
    values ('10000000-0000-4000-8000-00000000000a',
            now() - interval '2 minutes', 'SRID=4326;POINT(0 0)', 'phone')$$,
  '23505', null, 'une même position ne peut pas être enregistrée deux fois'
);

select throws_ok(
  $$insert into public.tracker_members (tracker_id, user_id, role)
    values ('10000000-0000-4000-8000-00000000000a',
            '00000000-0000-4000-8000-00000000000b', 'owner')$$,
  '23505', null, 'un traceur n’a qu’un seul propriétaire'
);

-- Les partitions ne sont pas exposées par l'API publique.
select is(
  (select count(*)::int from pg_inherits i
   join pg_class c on c.oid = i.inhrelid
   join pg_namespace n on n.oid = c.relnamespace
   where i.inhparent = 'public.positions'::regclass and n.nspname <> 'private'),
  0, 'toutes les partitions sont dans le schéma privé'
);
select ok(
  (select count(*) from pg_inherits where inhparent = 'public.positions'::regclass) >= 13,
  'les partitions couvrent au moins un an'
);

-- ---------------------------------------------------------------- Awa
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-00000000000a","role":"authenticated"}', true);

select results_eq('select name from public.trackers', $$values ('Moto de Awa')$$,
  'Awa ne voit que son traceur');
select is((select count(*)::int from public.positions), 2,
  'Awa ne lit que ses positions');
select is((select count(*)::int from public.last_positions), 1,
  'Awa ne lit que sa dernière position');
select is((select count(*)::int from public.tracker_members), 1,
  'Awa ne voit pas les membres des autres traceurs');
select is((select count(*)::int from public.profiles), 1,
  'Awa ne lit que son profil');

select throws_ok(
  $$insert into public.trackers (name, type, protocol, identifier, created_by)
    values ('Pirate', 'moto', 'phone', 'topp-pirate',
            '00000000-0000-4000-8000-00000000000a')$$,
  '42501', null, 'Awa ne peut pas créer de traceur sans passer par l’API'
);
select throws_ok(
  $$insert into public.positions (tracker_id, recorded_at, location, source)
    values ('10000000-0000-4000-8000-00000000000a', now(),
            'SRID=4326;POINT(-17 14)', 'phone')$$,
  '42501', null, 'Awa ne peut pas écrire de position directement'
);
select throws_ok(
  $$insert into public.tracker_members (tracker_id, user_id, role)
    values ('10000000-0000-4000-8000-00000000000b',
            '00000000-0000-4000-8000-00000000000a', 'viewer')$$,
  '42501', null, 'Awa ne peut pas s’ajouter au traceur de Bara'
);
select throws_ok(
  $$update public.trackers set name = 'Volé'$$,
  '42501', null, 'Awa ne peut modifier aucun traceur'
);
select throws_ok(
  $$delete from public.positions$$,
  '42501', null, 'Awa ne peut supprimer aucune position'
);
select throws_ok(
  $$insert into public.payments (user_id, provider, provider_ref, amount_xof)
    values ('00000000-0000-4000-8000-00000000000a', 'wave', 'faux', 2000)$$,
  '42501', null, 'Awa ne peut pas se déclarer un paiement'
);
select throws_ok(
  format('select * from private.%I',
         'positions_' || to_char(now() at time zone 'utc', 'YYYY_MM')),
  '42501', null, 'Awa ne peut pas lire une partition directement'
);

-- ---------------------------------------------------- Bara invite Awa
reset role;
insert into public.tracker_members (tracker_id, user_id, role) values
  ('10000000-0000-4000-8000-00000000000b',
   '00000000-0000-4000-8000-00000000000a', 'viewer');
set local role authenticated;
select is((select count(*)::int from public.trackers), 2,
  'une fois invitée, Awa voit aussi le camion');
select is((select count(*)::int from public.share_links), 0,
  'une simple lectrice ne voit pas les liens de partage');

-- ------------------------------------------------------------- anonyme
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select throws_ok($$select * from public.trackers$$, '42501', null,
  'un visiteur anonyme ne lit aucun traceur');
select throws_ok($$select * from public.last_positions$$, '42501', null,
  'un visiteur anonyme ne lit aucune position');

-- --------------------------------------------------------- suppression
reset role;
delete from auth.users where id = '00000000-0000-4000-8000-00000000000b';
select is(
  (select count(*)::int from public.positions
   where tracker_id = '10000000-0000-4000-8000-00000000000b'),
  0, 'supprimer un compte efface ses traceurs et leurs positions'
);

select * from finish();
rollback;
