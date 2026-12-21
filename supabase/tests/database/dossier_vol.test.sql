-- Prouve les déclarations de vol : un seul vol ouvert, accès réservé,
-- position floutée, direction en clair.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, phone) values
  ('00000000-0000-4000-8000-0000000000b1', '221770000009'),
  ('00000000-0000-4000-8000-0000000000b2', '221770000010');
insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('20000000-0000-4000-8000-0000000000b1', 'Taureau', 'animal', 'phone',
   'topp-vol-1', '00000000-0000-4000-8000-0000000000b1');

insert into public.theft_reports (tracker_id, reported_by, since) values
  ('20000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1',
   now() - interval '3 hours');
select throws_ok(
  $$insert into public.theft_reports (tracker_id, reported_by, since) values
    ('20000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1', now())$$,
  '23505', null, 'un seul vol en cours par traceur'
);
select throws_ok(
  $$update public.theft_reports set status = 'found'$$,
  '23514', null, 'retrouvé veut une date'
);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000b1"}';
select is((select count(*)::int from public.theft_reports), 1, 'le propriétaire voit sa déclaration');
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-0000000000b2"}';
select is((select count(*)::int from public.theft_reports), 0, 'un inconnu ne la voit pas');
select throws_ok('select * from public.community_watchers', '42501', null,
  'personne ne lit la position des voisins inscrits');
select throws_ok('select * from public.community_alerts', '42501', null,
  'les alertes de voisinage passent par l’API');
reset role;

select is(
  extensions.st_astext(private.blur('SRID=4326;POINT(-15.39567 15.34421)')::extensions.geometry),
  'POINT(-15.4 15.34)', 'la position est arrondie au kilomètre'
);
select is(
  private.heading_name('SRID=4326;POINT(-15.40 15.34)', 'SRID=4326;POINT(-15.40 15.40)'),
  'nord', 'parti vers le nord'
);
select is(
  private.heading_name('SRID=4326;POINT(-15.40 15.34)', 'SRID=4326;POINT(-15.4001 15.3401)'),
  null, 'sans déplacement, pas de direction'
);

select * from finish();
rollback;
