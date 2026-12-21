-- Topp : déclaration de vol, dossier pour la plainte, alerte aux éleveurs
-- voisins.
--
-- Vie privée : les éleveurs voisins ne voient qu'une zone d'environ 1 km,
-- l'espèce, l'effectif et la direction prise ; jamais le nom ni le numéro
-- de la victime. La position d'un voisin inscrit est elle aussi arrondie.

create type public.theft_status as enum ('stolen', 'found');

create table public.theft_reports (
  id uuid primary key default gen_random_uuid(),
  tracker_id uuid not null references public.trackers (id) on delete cascade,
  reported_by uuid not null references auth.users (id) on delete cascade,
  status public.theft_status not null default 'stolen',
  -- Dernier moment où l'animal était sûrement en sécurité.
  since timestamptz not null,
  reported_at timestamptz not null default now(),
  found_at timestamptz,
  note text check (char_length(note) <= 500),
  shared_with_community boolean not null default false,
  check (since <= reported_at),
  check ((status = 'found') = (found_at is not null))
);
-- Un seul vol en cours par traceur.
create unique index theft_reports_open on public.theft_reports (tracker_id)
  where status = 'stolen';
create index theft_reports_tracker_idx on public.theft_reports (tracker_id);

-- Liens vers le dossier PDF : seule l'empreinte du jeton est gardée.
create table public.theft_documents (
  token_hash bytea primary key,
  report_id uuid not null references public.theft_reports (id) on delete cascade,
  created_by uuid not null references auth.users (id) on delete cascade,
  expires_at timestamptz not null
);
create index theft_documents_report_idx on public.theft_documents (report_id);

-- Éleveurs qui acceptent d'être prévenus des vols proches.
create table public.community_watchers (
  user_id uuid primary key references auth.users (id) on delete cascade,
  location extensions.geography (point, 4326) not null,
  radius_km integer not null check (radius_km between 5 and 100),
  created_at timestamptz not null default now()
);

create table public.community_alerts (
  id bigint generated always as identity primary key,
  report_id uuid not null unique references public.theft_reports (id) on delete cascade,
  -- Position arrondie à 0,01° (environ 1 km).
  area extensions.geography (point, 4326) not null,
  label text not null check (char_length(label) <= 80),
  heading text check (char_length(heading) <= 20),
  status public.theft_status not null default 'stolen',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index community_alerts_area_idx on public.community_alerts using gist (area);

-- Tout passe par l'API ; les membres d'un traceur lisent ses déclarations.
revoke all on public.theft_reports, public.theft_documents,
  public.community_watchers, public.community_alerts from anon, authenticated;
grant select on public.theft_reports to authenticated;
alter table public.theft_reports enable row level security;
alter table public.theft_documents enable row level security;
alter table public.community_watchers enable row level security;
alter table public.community_alerts enable row level security;
create policy "Les membres lisent les déclarations de vol" on public.theft_reports
  for select to authenticated
  using ((select private.is_tracker_member(tracker_id)));

-- Arrondi à 0,01° : assez pour chercher, pas assez pour trouver une maison.
create function private.blur(point extensions.geography)
returns extensions.geography
language sql
immutable
set search_path = ''
as $$
  select extensions.st_setsrid(extensions.st_makepoint(
    round(extensions.st_x(point::extensions.geometry)::numeric, 2)::float8,
    round(extensions.st_y(point::extensions.geometry)::numeric, 2)::float8
  ), 4326)::extensions.geography;
$$;

-- Direction prise entre deux points, en clair : « nord », « sud-est »…
create function private.heading_name(origin extensions.geography, target extensions.geography)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when origin is null or target is null
      or extensions.st_distance(origin, target) < 500 then null
    else (array['nord', 'nord-est', 'est', 'sud-est', 'sud', 'sud-ouest', 'ouest', 'nord-ouest'])[
      (floor((degrees(extensions.st_azimuth(origin, target)) + 22.5) / 45)::int % 8) + 1
    ]
  end;
$$;

revoke all on function private.blur(extensions.geography) from public;
revoke all on function private.heading_name(extensions.geography, extensions.geography) from public;
