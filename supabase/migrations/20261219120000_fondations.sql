-- Topp : fondations de la base.
--
-- Principe de sécurité : l'application lit ses données directement dans
-- Supabase, sous Row Level Security. Toutes les écritures passent par l'API
-- NestJS, qui vérifie les droits avant d'écrire avec son propre accès.
-- Les rôles anon et authenticated n'ont donc aucun droit d'écriture.

create extension if not exists postgis with schema extensions;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
-- Les règles d'accès appellent des fonctions de ce schéma.
grant usage on schema private to authenticated;

-- ------------------------------------------------------------------ types

create type public.tracker_type as enum (
  'moto', 'car', 'truck', 'cattle', 'boat', 'parcel', 'tractor', 'person'
);
create type public.link_protocol as enum (
  'phone', 'gt06', 'h02', 'gps103', 'teltonika', 'jt808', 'osmand'
);
create type public.member_role as enum ('owner', 'viewer');
create type public.position_source as enum ('phone', 'device', 'sms');
create type public.alert_kind as enum ('left_zone', 'sos', 'not_returned');
create type public.payment_provider as enum ('wave', 'orange_money');
create type public.payment_status as enum ('pending', 'succeeded', 'failed', 'refunded');
create type public.subscription_status as enum ('active', 'past_due', 'canceled');

-- --------------------------------------------------------------- profils

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  phone text,
  display_name text check (char_length(display_name) <= 60),
  created_at timestamptz not null default now()
);

create function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, phone) values (new.id, new.phone);
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function private.handle_new_user();

-- -------------------------------------------------------------- traceurs

create table public.trackers (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 60),
  type public.tracker_type not null,
  protocol public.link_protocol not null,
  -- IMEI, numéro de série ou code généré : un appareil n'est suivi qu'une fois.
  identifier text not null unique
    check (identifier ~ '^[A-Za-z0-9_-]{4,64}$'),
  created_by uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table public.tracker_members (
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role public.member_role not null,
  created_at timestamptz not null default now(),
  primary key (tracker_id, user_id)
);
create index tracker_members_user_idx on public.tracker_members (user_id);

-- Un seul propriétaire par traceur.
create unique index tracker_members_one_owner
  on public.tracker_members (tracker_id) where role = 'owner';

create function private.add_tracker_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.tracker_members (tracker_id, user_id, role)
  values (new.id, new.created_by, 'owner');
  return new;
end;
$$;

create trigger on_tracker_created
after insert on public.trackers
for each row execute function private.add_tracker_owner();

-- Fonctions utilisées par les règles d'accès. SECURITY DEFINER évite qu'une
-- règle de tracker_members se rappelle elle-même.
create function private.is_tracker_member(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.tracker_members
    where tracker_id = target and user_id = (select auth.uid())
  );
$$;

create function private.is_tracker_owner(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.tracker_members
    where tracker_id = target
      and user_id = (select auth.uid())
      and role = 'owner'
  );
$$;

revoke all on function private.is_tracker_member(uuid) from public;
revoke all on function private.is_tracker_owner(uuid) from public;
grant execute on function private.is_tracker_member(uuid) to authenticated;
grant execute on function private.is_tracker_owner(uuid) to authenticated;

-- ------------------------------------------------------------- positions

-- Partitionnée par mois : purger un mois revient à supprimer une table.
create table public.positions (
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  recorded_at timestamptz not null,
  location extensions.geography (point, 4326) not null,
  speed_kmh real not null default 0 check (speed_kmh between 0 and 400),
  heading real not null default 0 check (heading >= 0 and heading < 360),
  accuracy_m real check (accuracy_m >= 0),
  battery smallint check (battery between 0 and 100),
  source public.position_source not null,
  received_at timestamptz not null default now(),
  -- Rend chaque envoi idempotent : une position renvoyée est ignorée.
  primary key (tracker_id, recorded_at)
) partition by range (recorded_at);

create index positions_location_idx on public.positions using gist (location);

-- Les partitions vivent dans le schéma privé : l'API publique n'expose que
-- la table mère, protégée par RLS.
create function private.create_position_partitions(months_ahead int default 3)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  first_month timestamp := date_trunc('month', now() at time zone 'utc');
  month_start timestamp;
begin
  -- Le mois précédent reste ouvert : un téléphone hors ligne peut envoyer
  -- tard des positions anciennes.
  for i in -1..months_ahead loop
    month_start := first_month + make_interval(months => i);
    execute format(
      'create table if not exists private.%I partition of public.positions
         for values from (%L) to (%L)',
      'positions_' || to_char(month_start, 'YYYY_MM'),
      month_start::text || '+00',
      (month_start + interval '1 month')::text || '+00'
    );
  end loop;
end;
$$;

revoke all on function private.create_position_partitions(int) from public;
select private.create_position_partitions(12);

-- Dernière position de chaque traceur : petite table suivie en temps réel
-- par l'application, au lieu de l'historique complet.
create table public.last_positions (
  tracker_id uuid primary key references public.trackers (id) on delete cascade,
  recorded_at timestamptz not null,
  location extensions.geography (point, 4326) not null,
  speed_kmh real not null,
  heading real not null,
  battery smallint,
  source public.position_source not null
);

create function private.update_last_position()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.last_positions as lp
    (tracker_id, recorded_at, location, speed_kmh, heading, battery, source)
  values
    (new.tracker_id, new.recorded_at, new.location, new.speed_kmh,
     new.heading, new.battery, new.source)
  on conflict (tracker_id) do update
    set recorded_at = excluded.recorded_at,
        location = excluded.location,
        speed_kmh = excluded.speed_kmh,
        heading = excluded.heading,
        battery = excluded.battery,
        source = excluded.source
    -- Une position ancienne arrivée en retard ne remplace pas la plus récente.
    where excluded.recorded_at > lp.recorded_at;
  return null;
end;
$$;

create trigger on_position_inserted
after insert on public.positions
for each row execute function private.update_last_position();

-- ---------------------------------------------------- zones et alertes

create table public.geofences (
  id uuid primary key default gen_random_uuid(),
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  center extensions.geography (point, 4326) not null,
  radius_m integer not null check (radius_m between 50 and 200000),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create index geofences_tracker_idx on public.geofences (tracker_id);

create table public.alerts (
  id bigint generated always as identity primary key,
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  kind public.alert_kind not null,
  occurred_at timestamptz not null default now(),
  location extensions.geography (point, 4326),
  details jsonb not null default '{}'
);
create index alerts_tracker_time_idx on public.alerts (tracker_id, occurred_at desc);

-- Liens de suivi : seule l'empreinte du jeton est gardée.
create table public.share_links (
  id uuid primary key default gen_random_uuid(),
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  token_hash bytea not null unique,
  created_by uuid not null references public.profiles (id) on delete cascade,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (expires_at > created_at)
);
create index share_links_tracker_idx on public.share_links (tracker_id);

-- ------------------------------------------------ abonnements et paiements

create table public.subscriptions (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  plan text not null,
  status public.subscription_status not null,
  current_period_end timestamptz not null,
  updated_at timestamptz not null default now()
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  provider public.payment_provider not null,
  -- Référence du fournisseur : empêche de compter deux fois un paiement.
  provider_ref text not null,
  amount_xof integer not null check (amount_xof > 0),
  status public.payment_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (provider, provider_ref)
);
create index payments_user_idx on public.payments (user_id);

-- ------------------------------------------------------- droits d'accès

-- Lecture seule pour les utilisateurs connectés, rien pour les anonymes.
-- Les règles sont explicites, quels que soient les droits par défaut du projet.
revoke all on all tables in schema public from anon, authenticated;
grant select on all tables in schema public to authenticated;
revoke all on all tables in schema private from anon, authenticated;

alter table public.profiles enable row level security;
alter table public.trackers enable row level security;
alter table public.tracker_members enable row level security;
alter table public.positions enable row level security;
alter table public.last_positions enable row level security;
alter table public.geofences enable row level security;
alter table public.alerts enable row level security;
alter table public.share_links enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payments enable row level security;

create policy "Chacun lit son profil" on public.profiles
  for select to authenticated using (id = (select auth.uid()));

create policy "Les membres lisent le traceur" on public.trackers
  for select to authenticated using ((select private.is_tracker_member(id)));

create policy "Les membres voient qui suit le traceur" on public.tracker_members
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

create policy "Les membres lisent les positions" on public.positions
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

create policy "Les membres lisent la dernière position" on public.last_positions
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

create policy "Les membres lisent les zones" on public.geofences
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

create policy "Les membres lisent les alertes" on public.alerts
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

create policy "Le propriétaire lit les liens de partage" on public.share_links
  for select to authenticated
  using ((select private.is_tracker_owner(tracker_id)));

create policy "Chacun lit son abonnement" on public.subscriptions
  for select to authenticated using (user_id = (select auth.uid()));

create policy "Chacun lit ses paiements" on public.payments
  for select to authenticated using (user_id = (select auth.uid()));

-- ----------------------------------------------- temps réel et entretien

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.last_positions, public.alerts;
  end if;

  -- Crée chaque mois les partitions à venir, si pg_cron est disponible.
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule(
      'topp-partitions-positions',
      '0 3 1 * *',
      'select private.create_position_partitions(12)'
    );
  end if;
end;
$$;
