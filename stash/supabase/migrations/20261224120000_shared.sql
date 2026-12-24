-- Collections shared with friends, where everyone adds places and votes.
-- People get in only with the invite code. All rules are here, so a modified
-- app cannot read another group's trip or vote for somebody else.

create table public.shared_collections (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 60),
  owner_id uuid not null references auth.users (id) on delete cascade,
  code text not null unique,
  created_at timestamptz not null default now()
);
create index shared_collections_owner_idx on public.shared_collections (owner_id);

create table public.shared_members (
  collection_id uuid not null references public.shared_collections (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (length(name) between 1 and 40),
  joined_at timestamptz not null default now(),
  primary key (collection_id, user_id)
);
create index shared_members_user_idx on public.shared_members (user_id);

create table public.shared_items (
  id uuid primary key default gen_random_uuid(),
  collection_id uuid not null references public.shared_collections (id) on delete cascade,
  added_by uuid default auth.uid() references auth.users (id) on delete set null,
  -- What it is, so two friends adding the same cafe make one entry.
  key text not null check (length(key) between 1 and 2000),
  title text not null check (length(title) between 1 and 300),
  category text not null default '' check (length(category) <= 20),
  city text not null default '' check (length(city) <= 80),
  address text not null default '' check (length(address) <= 300),
  latitude double precision check (latitude between -90 and 90),
  longitude double precision check (longitude between -180 and 180),
  url text not null default '' check (url = '' or url ~ '^https?://' and length(url) <= 2000),
  image_url text not null default '' check (image_url = '' or image_url ~ '^https?://' and length(image_url) <= 2000),
  -- The post it came from, such as "Top 5 cafes in Goa".
  from_title text not null default '' check (length(from_title) <= 300),
  created_at timestamptz not null default now(),
  unique (collection_id, key)
);
create index shared_items_added_by_idx on public.shared_items (added_by);

create table public.shared_votes (
  item_id uuid not null references public.shared_items (id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  primary key (item_id, user_id)
);
create index shared_votes_user_idx on public.shared_votes (user_id);

create table private.join_attempts (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index join_attempts_user_idx on private.join_attempts (user_id, at);

-- Worked out once for each request rather than for each row.
create function private.my_shared() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select collection_id from public.shared_members where user_id = (select auth.uid());
$$;

alter table public.shared_collections enable row level security;
alter table public.shared_members enable row level security;
alter table public.shared_items enable row level security;
alter table public.shared_votes enable row level security;
alter table private.join_attempts enable row level security;

create policy "Members see the collection" on public.shared_collections
  for select to authenticated using (id in (select private.my_shared()));
create policy "The owner renames it" on public.shared_collections
  for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "The owner deletes it" on public.shared_collections
  for delete to authenticated using (owner_id = (select auth.uid()));

create policy "Members see members" on public.shared_members
  for select to authenticated using (collection_id in (select private.my_shared()));

create policy "Members see items" on public.shared_items
  for select to authenticated using (collection_id in (select private.my_shared()));
create policy "Members add items" on public.shared_items
  for insert to authenticated
  with check (added_by = (select auth.uid()) and collection_id in (select private.my_shared()));
create policy "Whoever added it, or the owner, removes it" on public.shared_items
  for delete to authenticated
  using (
    collection_id in (select private.my_shared())
    and (added_by = (select auth.uid()) or collection_id in (
      select id from public.shared_collections where owner_id = (select auth.uid())))
  );

-- Looking an item up follows the rules above, so only members get through.
create policy "Members see votes" on public.shared_votes
  for select to authenticated using (item_id in (select id from public.shared_items));
create policy "Members vote as themselves" on public.shared_votes
  for insert to authenticated
  with check (user_id = (select auth.uid()) and item_id in (select id from public.shared_items));
create policy "Members take back their vote" on public.shared_votes
  for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.shared_collections, public.shared_members, public.shared_items,
  public.shared_votes from anon, authenticated;
grant select, delete on public.shared_collections, public.shared_items,
  public.shared_votes to authenticated;
grant select on public.shared_members to authenticated;
grant update (name) on public.shared_collections to authenticated;
-- Who added or voted is filled in here, never sent by the app.
grant insert (collection_id, key, title, category, city, address, latitude,
  longitude, url, image_url, from_title) on public.shared_items to authenticated;
grant insert (item_id) on public.shared_votes to authenticated;
revoke all on private.join_attempts from public, anon, authenticated;

create function private.shared_items_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.shared_items
      where collection_id = new.collection_id) >= 300 then
    raise exception 'too_many_items';
  end if;
  return new;
end;
$$;
create trigger shared_items_limit before insert on public.shared_items
  for each row execute function private.shared_items_limit();

-- Eight characters without look-alikes: about a trillion possibilities.
create function private.new_shared_code() returns text
language sql volatile set search_path = '' as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', get_byte(b, i) % 32 + 1, 1), '')
  from (select extensions.gen_random_bytes(8) as b) r, generate_series(0, 7) i;
$$;

create function private.person_name(p text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(nullif(left(trim(p), 40), ''), 'Friend');
$$;

create function private.create_shared(p_name text, p_me text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  made uuid;
begin
  if me is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if (select count(*) from public.shared_collections where owner_id = me) >= 50 then
    raise exception 'too_many_collections';
  end if;
  insert into public.shared_collections (name, owner_id, code)
  values (trim(p_name), me, private.new_shared_code()) returning id into made;
  insert into public.shared_members (collection_id, user_id, name)
  values (made, me, private.person_name(p_me));
  return made;
end;
$$;

-- Answers with a word instead of an error, so wrong tries are remembered.
create function private.join_shared(p_code text, p_me text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  target uuid;
begin
  if me is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  -- One at a time for each person, so tries cannot be raced past the limit.
  perform pg_advisory_xact_lock(724003, hashtext(me::text));
  delete from private.join_attempts where user_id = me and at < now() - interval '1 hour';
  if (select count(*) from private.join_attempts where user_id = me) >= 10 then
    return 'locked';
  end if;
  select id into target from public.shared_collections
  where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'))
  for update; -- so two people cannot both take the last seat
  if target is null then
    insert into private.join_attempts (user_id) values (me);
    return 'wrong';
  end if;
  if exists (select 1 from public.shared_members
             where collection_id = target and user_id = me) then
    return target::text;
  end if;
  if (select count(*) from public.shared_members where collection_id = target) >= 50 then
    return 'full';
  end if;
  insert into public.shared_members (collection_id, user_id, name)
  values (target, me, private.person_name(p_me));
  return target::text;
end;
$$;

-- Leaving, or the owner removing somebody. Their votes go too. A removed
-- person knows the old code, so it changes.
create function private.remove_shared_member(p_id uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  boss uuid;
begin
  select owner_id into boss from public.shared_collections where id = p_id;
  if me is null or boss is null or p_user = boss or me not in (p_user, boss) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  delete from public.shared_votes v using public.shared_items i
  where v.item_id = i.id and i.collection_id = p_id and v.user_id = p_user;
  delete from public.shared_members where collection_id = p_id and user_id = p_user;
  if me = boss then
    update public.shared_collections set code = private.new_shared_code() where id = p_id;
  end if;
end;
$$;

revoke execute on function private.my_shared(), private.shared_items_limit(),
  private.new_shared_code(), private.person_name(text),
  private.create_shared(text, text), private.join_shared(text, text),
  private.remove_shared_member(uuid, uuid) from public, anon, authenticated;
grant execute on function private.my_shared(), private.create_shared(text, text),
  private.join_shared(text, text), private.remove_shared_member(uuid, uuid) to authenticated;

-- What the app calls. These run as the caller; the checks are above.
create function public.create_shared(p_name text, p_me text) returns uuid
language sql security invoker set search_path = '' as $$
  select private.create_shared(p_name, p_me);
$$;
create function public.join_shared(p_code text, p_me text) returns text
language sql security invoker set search_path = '' as $$
  select private.join_shared(p_code, p_me);
$$;
create function public.remove_shared_member(p_id uuid, p_user uuid) returns void
language sql security invoker set search_path = '' as $$
  select private.remove_shared_member(p_id, p_user);
$$;
revoke execute on function public.create_shared(text, text), public.join_shared(text, text),
  public.remove_shared_member(uuid, uuid) from public, anon;
grant execute on function public.create_shared(text, text), public.join_shared(text, text),
  public.remove_shared_member(uuid, uuid) to authenticated;
