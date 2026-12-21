-- Prouve les troupeaux : lecture réservée, alerte d'animal isolé.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000a7', '221770000007'),
  ('00000000-0000-4000-8000-0000000000a8', '221770000008');
insert into public.herds (id, owner_id, name, head_count, isolation_m) values
  ('30000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000a7',
   'Troupeau de Samba', 40, 500);
insert into public.trackers (id, name, type, protocol, identifier, created_by, herd_id) values
  ('20000000-0000-4000-8000-0000000000a1', 'Collier 1', 'animal', 'phone',
   'topp-c1', '00000000-0000-4000-8000-0000000000a7', '30000000-0000-4000-8000-000000000001'),
  ('20000000-0000-4000-8000-0000000000a2', 'Collier 2', 'animal', 'phone',
   'topp-c2', '00000000-0000-4000-8000-0000000000a7', '30000000-0000-4000-8000-000000000001');

create function pg_temp.at(collar text, minutes int, lng float8, lat float8) returns void
language sql as $$
  insert into public.positions (tracker_id, recorded_at, location, source)
  values (collar::uuid, now() - make_interval(mins => 120 - minutes),
          extensions.st_setsrid(extensions.st_makepoint(lng, lat), 4326)::extensions.geography,
          'phone');
$$;
create function pg_temp.isolated() returns int language sql as $$
  select count(*)::int from public.alerts where kind = 'isolated';
$$;

-- Lecture : le propriétaire voit son troupeau, un inconnu non.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000a7"}';
select is((select count(*)::int from public.herds), 1, 'le propriétaire voit son troupeau');
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000a8"}';
select is((select count(*)::int from public.herds), 0, 'un inconnu ne voit rien');
select throws_ok(
  $$insert into public.herds (owner_id, name, head_count)
    values ('00000000-0000-4000-8000-0000000000a8', 'X', 3)$$,
  '42501', null, 'pas d’écriture directe'
);
reset role;

-- Seul collier avec des nouvelles : rien à comparer.
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 0, -15.400, 15.340);
select is(pg_temp.isolated(), 0, 'un collier seul ne s’isole de personne');

-- Les deux colliers ensemble.
select pg_temp.at('20000000-0000-4000-8000-0000000000a2', 1, -15.401, 15.340);
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 2, -15.400, 15.341);

-- Le collier 1 s'éloigne à 2 km : un point, puis deux.
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 10, -15.382, 15.345);
select is(pg_temp.isolated(), 0, 'un point loin : on attend');
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 15, -15.381, 15.346);
select is(pg_temp.isolated(), 1, 'deux points loin du troupeau : animal isolé');
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 20, -15.380, 15.347);
select is(pg_temp.isolated(), 1, 'une seule alerte tant qu’il reste à l’écart');

-- Il revient : l'alerte se réarme.
select pg_temp.at('20000000-0000-4000-8000-0000000000a1', 30, -15.400, 15.340);
select is(
  (select isolation_alerted from public.trackers where id = '20000000-0000-4000-8000-0000000000a1'),
  false, 'revenu au troupeau : réarmée'
);

select * from finish();
rollback;
