-- Étape 11 : réglage des boîtiers depuis l'application.
-- La passerelle note la dernière connexion d'un boîtier, même sans position :
-- l'application peut dire « boîtier connecté, en attente du GPS ».
alter table public.trackers add column device_seen_at timestamptz;

comment on column public.trackers.device_seen_at is
  'Dernière connexion du boîtier à la passerelle (mise à jour au plus toutes les 5 minutes).';
