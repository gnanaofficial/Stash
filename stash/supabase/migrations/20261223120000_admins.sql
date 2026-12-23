-- Admins, app-wide settings and places added for everyone.
-- No admin can change anything alone: a change applies when every admin has
-- accepted it, or when somebody enters the secret code. All of that is decided
-- here, so a modified app cannot get around it.
-- Admins and the code are only set by the owner, with supabase/setup.mjs.

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;
create extension if not exists pgcrypto with schema extensions;

-- Tied to the account, not to an email, because sign-up does not prove that
-- an email belongs to the person typing it.
create table public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  added_at timestamptz not null default now()
);

create table public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

create table public.featured_places (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null,
  city text not null default '',
  address text not null default '',
  latitude double precision not null,
  longitude double precision not null,
  price text not null default '',
  created_at timestamptz not null default now()
);

create table public.admin_changes (
  id uuid primary key default gen_random_uuid(),
  kind text not null,
  payload jsonb not null,
  status text not null default 'waiting'
    check (status in ('waiting', 'applied', 'rejected')),
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  decided_by uuid references auth.users (id) on delete set null,
  decided_at timestamptz,
  used_code boolean not null default false
);

create table public.admin_approvals (
  change_id uuid not null references public.admin_changes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (change_id, user_id)
);

create table private.admin_code (
  only_row boolean primary key default true check (only_row),
  hash text not null
);

create table private.code_attempts (
  at timestamptz not null default now(),
  user_id uuid not null
);

create function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins where user_id = (select auth.uid()));
$$;

alter table public.admins enable row level security;
alter table public.app_settings enable row level security;
alter table public.featured_places enable row level security;
alter table public.admin_changes enable row level security;
alter table public.admin_approvals enable row level security;
alter table private.admin_code enable row level security;
alter table private.code_attempts enable row level security;

create policy "Anyone can read app settings" on public.app_settings
  for select to anon, authenticated using (true);
create policy "Anyone can read featured places" on public.featured_places
  for select to anon, authenticated using (true);
create policy "Admins see admins" on public.admins
  for select to authenticated using ((select private.is_admin()));
create policy "Admins see changes" on public.admin_changes
  for select to authenticated using ((select private.is_admin()));
create policy "Admins see approvals" on public.admin_approvals
  for select to authenticated using ((select private.is_admin()));

-- Nobody writes to these tables directly, admins included.
revoke all on public.admins, public.app_settings, public.featured_places,
  public.admin_changes, public.admin_approvals from anon, authenticated;
grant select on public.app_settings, public.featured_places to anon, authenticated;
grant select on public.admins, public.admin_changes, public.admin_approvals to authenticated;
grant select on public.app_settings to service_role;
revoke all on private.admin_code, private.code_attempts from public, anon, authenticated;

create function private.check_payload(p_kind text, p jsonb) returns void
language plpgsql immutable set search_path = '' as $$
declare
  ok boolean := false;
begin
  if p_kind = 'setting' then
    ok := case p ->> 'key'
      when 'announcement' then
        jsonb_typeof(p -> 'value') = 'string' and length(p ->> 'value') <= 160
      when 'smart_answers' then jsonb_typeof(p -> 'value') = 'boolean'
      when 'ai_daily_limit' then
        jsonb_typeof(p -> 'value') = 'number'
        and (p ->> 'value') ~ '^[0-9]{1,3}$' and (p ->> 'value')::integer <= 500
      else false end;
  elsif p_kind = 'add_place' then
    ok := length(trim(p ->> 'name')) between 2 and 80
      and p ->> 'category' in ('food', 'cafe', 'shopping', 'experience', 'hotel')
      and length(coalesce(p ->> 'city', '')) <= 80
      and length(coalesce(p ->> 'address', '')) <= 160
      and length(coalesce(p ->> 'price', '')) <= 8
      and jsonb_typeof(p -> 'latitude') = 'number'
      and jsonb_typeof(p -> 'longitude') = 'number'
      and (p ->> 'latitude')::double precision between -90 and 90
      and (p ->> 'longitude')::double precision between -180 and 180;
  elsif p_kind = 'remove_place' then
    ok := (p ->> 'id') ~ '^[0-9a-f-]{36}$';
  end if;
  if ok is not true then
    raise exception 'invalid_change';
  end if;
end;
$$;

-- Internal: nobody can call this one from outside.
create function private.apply_change(p_id uuid, p_code boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.admin_changes;
begin
  select * into strict c from public.admin_changes where id = p_id;
  if c.kind = 'setting' then
    insert into public.app_settings (key, value)
    values (c.payload ->> 'key', c.payload -> 'value')
    on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif c.kind = 'add_place' then
    insert into public.featured_places
      (name, category, city, address, latitude, longitude, price)
    values (
      trim(c.payload ->> 'name'), c.payload ->> 'category',
      coalesce(c.payload ->> 'city', ''), coalesce(c.payload ->> 'address', ''),
      (c.payload ->> 'latitude')::double precision,
      (c.payload ->> 'longitude')::double precision,
      coalesce(c.payload ->> 'price', ''));
  elsif c.kind = 'remove_place' then
    delete from public.featured_places where id = (c.payload ->> 'id')::uuid;
  end if;
  update public.admin_changes
  set status = 'applied', decided_by = (select auth.uid()), decided_at = now(),
      used_code = p_code
  where id = p_id;
end;
$$;

-- Locks a change that can still be decided, or says why not.
create function private.open_change(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  perform 1 from public.admin_changes
  where id = p_id and status = 'waiting' and created_at > now() - interval '7 days'
  for update;
  if not found then
    raise exception 'not_waiting';
  end if;
end;
$$;

create function private.accept(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  missing integer;
  total integer;
begin
  perform private.open_change(p_id);
  insert into public.admin_approvals (change_id, user_id)
  values (p_id, (select auth.uid())) on conflict do nothing;
  select count(*), count(*) filter (where a.user_id is null) into total, missing
  from public.admins m
  left join public.admin_approvals a on a.user_id = m.user_id and a.change_id = p_id;
  -- A single admin has nobody to ask, so only the code will do.
  if missing = 0 and total > 1 then
    perform private.apply_change(p_id, false);
    return 'applied';
  end if;
  return 'waiting';
end;
$$;

create function private.propose(p_kind text, p_payload jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  new_id uuid;
begin
  if not private.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  perform private.check_payload(p_kind, p_payload);
  insert into public.admin_changes (kind, payload, created_by)
  values (p_kind, p_payload, (select auth.uid())) returning id into new_id;
  perform private.accept(new_id);
  return new_id::text;
end;
$$;

create function private.reject(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.open_change(p_id);
  update public.admin_changes
  set status = 'rejected', decided_by = (select auth.uid()), decided_at = now()
  where id = p_id;
end;
$$;

-- Answers with a word instead of an error, so wrong tries are remembered.
create function private.use_code(p_id uuid, p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  stored text;
begin
  perform private.open_change(p_id);
  -- One at a time, so tries cannot be raced past the limit.
  perform pg_advisory_xact_lock(724002);
  delete from private.code_attempts where at < now() - interval '1 hour';
  if (select count(*) from private.code_attempts) >= 5 then
    return 'locked';
  end if;
  select hash into stored from private.admin_code;
  if stored is null then
    return 'no_code';
  end if;
  if extensions.crypt(coalesce(p_code, ''), stored) <> stored then
    insert into private.code_attempts (user_id) values ((select auth.uid()));
    return 'wrong';
  end if;
  perform private.apply_change(p_id, true);
  return 'applied';
end;
$$;

revoke execute on all functions in schema private from public, anon, authenticated;
grant execute on function private.is_admin(), private.propose(text, jsonb),
  private.accept(uuid), private.reject(uuid), private.use_code(uuid, text)
  to authenticated;

-- What the app calls. These run as the caller; the checks are above.
create function public.admin_propose(p_kind text, p_payload jsonb) returns text
language sql security invoker set search_path = '' as $$
  select private.propose(p_kind, p_payload);
$$;
create function public.admin_accept(p_id uuid) returns text
language sql security invoker set search_path = '' as $$
  select private.accept(p_id);
$$;
create function public.admin_reject(p_id uuid) returns void
language sql security invoker set search_path = '' as $$
  select private.reject(p_id);
$$;
create function public.admin_use_code(p_id uuid, p_code text) returns text
language sql security invoker set search_path = '' as $$
  select private.use_code(p_id, p_code);
$$;
revoke execute on function public.admin_propose(text, jsonb),
  public.admin_accept(uuid), public.admin_reject(uuid),
  public.admin_use_code(uuid, text) from public, anon;
grant execute on function public.admin_propose(text, jsonb),
  public.admin_accept(uuid), public.admin_reject(uuid),
  public.admin_use_code(uuid, text) to authenticated;

-- The assistant already asks this before every AI answer, so the admins'
-- limit and off switch work without uploading the assistant again.
create or replace function public.count_ai_use(p_user uuid, p_limit integer)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  insert into public.ai_usage as u (user_id, day, uses)
  select p_user, (now() at time zone 'utc')::date, 1
  where coalesce(
    (select value::boolean from public.app_settings where key = 'smart_answers'), true)
  on conflict (user_id, day) do update set uses = u.uses + 1
  returning uses <= coalesce(
    (select value::integer from public.app_settings where key = 'ai_daily_limit'), p_limit);
$$;
