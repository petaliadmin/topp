begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into auth.users (id, phone) values ('10000000-0000-4000-8000-0000000000e1', '221770000301');
insert into public.trackers (id, name, type, protocol, identifier, created_by) values
  ('20000000-0000-4000-8000-0000000000e1', 'Vache Ndaga', 'cattle', 'phone', 'PUSHTEST01',
   '10000000-0000-4000-8000-0000000000e1');

select has_table('public', 'push_devices', 'table des téléphones à prévenir');
select lives_ok(
  $$insert into public.alerts (tracker_id, kind) values
      ('20000000-0000-4000-8000-0000000000e1', 'sos')$$,
  'une alerte s''insère même sans pg_net ni secrets'
);
select is(
  (select pushed_at from public.alerts where tracker_id = '20000000-0000-4000-8000-0000000000e1'),
  null, 'la nouvelle alerte attend son envoi'
);
select throws_ok(
  $$insert into public.push_devices (token, user_id, platform)
    values ('court', '10000000-0000-4000-8000-0000000000e1', 'android')$$,
  '23514', null, 'un jeton trop court est refusé'
);

set local role authenticated;
set local request.jwt.claims to '{"sub":"10000000-0000-4000-8000-0000000000e1","role":"authenticated"}';
select is((select count(*) from public.push_devices)::int, 0, 'aucun accès direct aux jetons');
reset role;

select lives_ok($$select private.request_push()$$, 'sans secrets, la demande ne fait rien');

select * from finish();
rollback;
