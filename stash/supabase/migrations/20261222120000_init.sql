-- Stash tables. Safe to run on a new project; it never drops anything.
-- Ids are chosen on the phone and every account starts with the same default
-- collections, so an id is only unique together with its owner.

create table public.collections (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  name text not null,
  emoji text not null default 'icon_0',
  color_index integer not null default 0,
  description text not null default '',
  tags text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create table public.resources (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id text not null,
  collection_id text not null,
  collection_ids text[] not null default '{}',
  url text not null,
  title text not null default '',
  description text not null default '',
  thumbnail_url text not null default '',
  type text not null default 'link',
  source text not null default 'web',
  notes text not null default '',
  tags text[] not null default '{}',
  latitude double precision,
  longitude double precision,
  location_name text,
  is_favorite boolean not null default false,
  processing_state text not null default 'organized',
  created_at timestamptz not null default now(),
  primary key (user_id, id)
);

create index resources_user_created_idx on public.resources (user_id, created_at desc);

-- How many AI questions each account asked per day. Only the server uses it.
create table public.ai_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  uses integer not null default 0,
  primary key (user_id, day)
);

alter table public.collections enable row level security;
alter table public.resources enable row level security;
alter table public.ai_usage enable row level security;

create policy "Owners manage their collections" on public.collections
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Owners manage their resources" on public.resources
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Signed-out visitors get nothing; signed-in users only pass through the
-- policies above. New projects no longer grant these automatically.
revoke all on public.collections, public.resources, public.ai_usage from anon, authenticated;
grant select, insert, update, delete on public.collections, public.resources to authenticated;
grant select, insert, update on public.ai_usage to service_role;

-- Counts one question and says whether the account is still under its limit.
create function public.count_ai_use(p_user uuid, p_limit integer)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  insert into public.ai_usage as u (user_id, day, uses)
  values (p_user, (now() at time zone 'utc')::date, 1)
  on conflict (user_id, day) do update set uses = u.uses + 1
  returning uses <= p_limit;
$$;

revoke execute on function public.count_ai_use(uuid, integer) from public, anon, authenticated;
grant execute on function public.count_ai_use(uuid, integer) to service_role;
