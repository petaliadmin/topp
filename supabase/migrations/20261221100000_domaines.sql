-- Topp : domaine d'utilisation choisi à l'entrée de l'application.
--
-- Le domaine adapte l'interface (vocabulaire, types proposés, alertes) ;
-- il ne restreint aucun droit. Nul tant que l'utilisateur n'a pas choisi.
create type public.app_domain as enum (
  'elevage', 'peche', 'famille', 'transport', 'agriculture'
);

alter table public.profiles
  add column domain public.app_domain,
  add column domain_updated_at timestamptz;

-- Un animal seul (vache, cheval…) porteur d'un collier ; « cattle » reste
-- le troupeau.
alter type public.tracker_type add value if not exists 'animal';
