-- Étape 10 : alertes poussées sur le téléphone, même application fermée.
--
-- Une alerte insérée par les déclencheurs (zones, nuit, vol…) demande à
-- l'API, par pg_net, d'envoyer les notifications Firebase. Une tâche par
-- minute relance celles qui n'ont pas pu partir. Tant que l'adresse et le
-- secret ne sont pas dans le coffre (Vault), rien n'est appelé.

do $$
begin
  create extension if not exists pg_net with schema extensions;
exception when others then
  raise notice 'pg_net indisponible : notifications désactivées (%).', sqlerrm;
end
$$;

create type public.push_platform as enum ('android', 'ios');

create table public.push_devices (
  -- Jeton Firebase du téléphone ; il change parfois, l'application le renvoie.
  token text primary key check (char_length(token) between 20 and 4096),
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform public.push_platform not null,
  updated_at timestamptz not null default now()
);
create index push_devices_user_idx on public.push_devices (user_id);

alter table public.push_devices enable row level security;
create policy "Aucun accès direct" on public.push_devices for all using (false);

alter table public.alerts
  add column pushed_at timestamptz,
  add column push_claimed_at timestamptz,
  add column push_attempts smallint not null default 0;

-- Les alertes déjà là ne sont pas envoyées après coup.
update public.alerts set pushed_at = occurred_at where pushed_at is null;

create index alerts_push_pending_idx on public.alerts (id) where pushed_at is null;

-- Appelle l'API si pg_net et les secrets existent ; ne bloque jamais l'alerte.
create function private.request_push()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  push_url text;
  push_secret text;
begin
  if not exists (select from pg_extension where extname = 'pg_net')
     or to_regclass('vault.decrypted_secrets') is null then
    return;
  end if;
  execute $q$select
      max(decrypted_secret) filter (where name = 'topp_push_url'),
      max(decrypted_secret) filter (where name = 'topp_push_secret')
    from vault.decrypted_secrets
    where name in ('topp_push_url', 'topp_push_secret')$q$
    into push_url, push_secret;
  if push_url is null or push_secret is null then
    return;
  end if;
  execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
             headers := jsonb_build_object(''content-type'', ''application/json'',
                                           ''x-push-secret'', $2),
             timeout_milliseconds := 10000)'
    using push_url, push_secret;
exception when others then
  raise warning 'request_push : %', sqlerrm;
end;
$$;

create function private.alerts_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.request_push();
  return null;
end;
$$;

-- Une seule demande par instruction, même si elle crée plusieurs alertes.
create trigger on_alerts_inserted
after insert on public.alerts
for each statement execute function private.alerts_inserted();

do $$
begin
  if exists (select from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'topp-notifications',
      '* * * * *',
      $c$select private.request_push()
         where exists (select from public.alerts where pushed_at is null)$c$
    );
  end if;
end
$$;
