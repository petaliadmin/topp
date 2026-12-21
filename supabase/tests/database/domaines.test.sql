-- Prouve que le domaine est porté par le profil et ne s’écrit que par l’API.
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

select has_column('public', 'profiles', 'domain', 'le profil porte le domaine choisi');
select enum_has_labels(
  'public', 'app_domain',
  array['elevage', 'peche', 'famille', 'transport', 'agriculture'],
  'les cinq domaines existent'
);
select ok(
  'animal' = any(enum_range(null::public.tracker_type)::text[]),
  'un animal seul peut être suivi'
);

-- Le domaine ne s'écrit que par l'API : aucun droit d'écriture direct.
select ok(
  not has_table_privilege('authenticated', 'public.profiles', 'UPDATE'),
  'un utilisateur ne modifie pas son profil sans passer par l’API'
);

select * from finish();
rollback;
