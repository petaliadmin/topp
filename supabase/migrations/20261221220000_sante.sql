-- Topp : santé du troupeau. Immobilité prolongée en journée, carnet
-- sanitaire avec rappels, points d'eau et pâturages partagés.

alter type public.alert_kind add value if not exists 'immobile';

-- Les tables réservées à l'API le disent explicitement (aucune lecture
-- directe), plutôt que par absence de règle.
create policy "Aucun accès direct" on public.theft_documents for select to authenticated using (false);
create policy "Aucun accès direct" on public.community_watchers for select to authenticated using (false);
create policy "Aucun accès direct" on public.community_alerts for select to authenticated using (false);

-- Immobilité : un animal qui ne bouge plus de 50 m pendant `still_minutes`
-- entre 7 h et 19 h (heure du Sénégal) est peut-être malade, blessé ou mort.
-- La nuit, le repos est normal : la surveillance s'arrête.
alter table public.trackers
  add column still_minutes integer check (still_minutes between 60 and 720),
  add column still_anchor extensions.geography (point, 4326),
  add column still_since timestamptz,
  add column still_alerted boolean not null default false;

create function private.check_still()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  t record;
begin
  select still_minutes, still_anchor, still_since, still_alerted
  into t
  from public.trackers
  where id = new.tracker_id and still_minutes is not null
  for update;
  if not found then
    return null;
  end if;

  if not private.in_window(new.recorded_at, '07:00', '19:00') then
    if t.still_anchor is not null then
      update public.trackers set still_anchor = null, still_since = null, still_alerted = false
        where id = new.tracker_id;
    end if;
    return null;
  end if;

  if t.still_anchor is null or extensions.st_distance(t.still_anchor, new.location) > 50 then
    update public.trackers
      set still_anchor = new.location, still_since = new.recorded_at, still_alerted = false
      where id = new.tracker_id;
    return null;
  end if;

  if not t.still_alerted
     and new.recorded_at - t.still_since >= make_interval(mins => t.still_minutes) then
    update public.trackers set still_alerted = true where id = new.tracker_id;
    insert into public.alerts (tracker_id, kind, occurred_at, location, details)
    values (new.tracker_id, 'immobile', new.recorded_at, new.location,
            jsonb_build_object('still_minutes',
              floor(extract(epoch from new.recorded_at - t.still_since) / 60)::int));
  end if;
  return null;
end;
$$;

create trigger on_last_position_still
after insert or update on public.last_positions
for each row execute function private.check_still();

-- Carnet sanitaire d'un troupeau.
create table public.herd_care (
  id uuid primary key default gen_random_uuid(),
  herd_id uuid not null references public.herds (id) on delete cascade,
  kind text not null check (kind in ('vaccination', 'deworming', 'treatment', 'vet_visit', 'other')),
  label text not null check (char_length(label) between 1 and 80),
  done_on date not null,
  next_due date check (next_due is null or next_due > done_on),
  heads integer check (heads between 1 and 10000),
  note text check (char_length(note) <= 300),
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
create index herd_care_herd_idx on public.herd_care (herd_id, done_on desc);

-- Points d'eau et pâturages repérés par les éleveurs.
create table public.water_points (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('forage', 'puits', 'mare', 'abreuvoir', 'paturage')),
  name text not null check (char_length(name) between 1 and 60),
  location extensions.geography (point, 4326) not null,
  -- Partagé : visible des éleveurs à moins de 50 km.
  shared boolean not null default false,
  status text not null default 'ok' check (status in ('ok', 'dry', 'broken')),
  status_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index water_points_location_idx on public.water_points using gist (location);
create index water_points_owner_idx on public.water_points (created_by);

revoke all on public.herd_care, public.water_points from anon, authenticated;
grant select on public.herd_care, public.water_points to authenticated;
alter table public.herd_care enable row level security;
alter table public.water_points enable row level security;
create policy "Propriétaire et membres lisent le carnet" on public.herd_care
  for select to authenticated
  using (exists (
    select 1 from public.herds h
    where h.id = herd_care.herd_id
      and (h.owner_id = (select auth.uid())
           or exists (select 1 from public.trackers t
                      where t.herd_id = h.id and (select private.is_tracker_member(t.id))))
  ));
create policy "Chacun lit ses points d’eau et ceux partagés" on public.water_points
  for select to authenticated
  using (shared or created_by = (select auth.uid()));

revoke all on function private.check_still() from public;
