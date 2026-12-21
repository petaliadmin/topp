-- Topp : troupeaux et colliers sentinelles.
--
-- Un troupeau compte son effectif réel ; quelques colliers le suivent (un
-- pour vingt têtes suffit souvent). Un collier qui s'éloigne trop des
-- autres signale un animal isolé : perdu, blessé ou emmené.

alter type public.alert_kind add value if not exists 'isolated';

create table public.herds (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  species text not null default 'bovins'
    check (species in ('bovins', 'ovins', 'caprins', 'mixte', 'chevaux', 'autre')),
  head_count integer not null check (head_count between 1 and 10000),
  -- Distance au collier le plus proche au-delà de laquelle alerter.
  isolation_m integer check (isolation_m between 100 and 10000),
  created_at timestamptz not null default now()
);
create index herds_owner_idx on public.herds (owner_id);

alter table public.trackers
  add column herd_id uuid references public.herds (id) on delete set null,
  add column isolation_streak smallint not null default 0,
  add column isolation_alerted boolean not null default false;
create index trackers_herd_idx on public.trackers (herd_id) where herd_id is not null;

-- Lecture : le propriétaire, et quiconque suit un collier du troupeau.
revoke all on public.herds from anon, authenticated;
grant select on public.herds to authenticated;
alter table public.herds enable row level security;
create policy "Propriétaire et membres lisent le troupeau" on public.herds
  for select to authenticated
  using (
    owner_id = (select auth.uid())
    or exists (
      select 1 from public.trackers t
      where t.herd_id = herds.id and (select private.is_tracker_member(t.id))
    )
  );

create function private.check_isolation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  t record;
  nearest double precision;
begin
  select tr.isolation_streak, tr.isolation_alerted, h.id as herd_id, h.isolation_m
  into t
  from public.trackers tr
  join public.herds h on h.id = tr.herd_id
  where tr.id = new.tracker_id and h.isolation_m is not null
  for update of tr;
  if not found then
    return null;
  end if;

  -- Seuls comptent les colliers qui ont donné des nouvelles récentes : un
  -- collier muet est traité par l'alerte de silence, pas ici.
  select min(extensions.st_distance(lp.location, new.location))
  into nearest
  from public.last_positions lp
  join public.trackers other on other.id = lp.tracker_id
  where other.herd_id = t.herd_id and other.id <> new.tracker_id
    and lp.recorded_at between new.recorded_at - interval '2 hours'
                           and new.recorded_at + interval '10 minutes';
  if nearest is null then
    return null;
  end if;

  if nearest <= t.isolation_m then
    if t.isolation_streak <> 0 or t.isolation_alerted then
      update public.trackers set isolation_streak = 0, isolation_alerted = false
        where id = new.tracker_id;
    end if;
    return null;
  end if;

  if t.isolation_alerted then
    return null;
  end if;
  if t.isolation_streak + 1 < 2 then
    update public.trackers set isolation_streak = t.isolation_streak + 1
      where id = new.tracker_id;
    return null;
  end if;

  update public.trackers set isolation_streak = 0, isolation_alerted = true
    where id = new.tracker_id;
  insert into public.alerts (tracker_id, kind, occurred_at, location, details)
  values (new.tracker_id, 'isolated', new.recorded_at, new.location,
          jsonb_build_object('nearest_m', round(nearest)::int));
  return null;
end;
$$;

create trigger on_last_position_isolation
after insert or update on public.last_positions
for each row execute function private.check_isolation();

revoke all on function private.check_isolation() from public;
