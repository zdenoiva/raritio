-- Raritio — Supabase schema for shared binders, friends and keepalive.
-- Run this once in the Supabase SQL Editor.

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null default 'Raritio hráč',
  friend_code text not null unique,
  theme text not null default 'classic',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles drop column if exists email;

alter table public.profiles
  drop constraint if exists profiles_theme_check;
alter table public.profiles
  add constraint profiles_theme_check
  check (theme in ('classic', 'poke', 'magic', 'stone', 'glass'));

alter table public.profiles enable row level security;

drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select using (auth.uid() = id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert with check (auth.uid() = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = id) with check (auth.uid() = id);

-- ---------------------------------------------------------------------------
-- Friends
-- ---------------------------------------------------------------------------
create table if not exists public.friendships (
  user_id uuid not null references auth.users(id) on delete cascade,
  friend_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, friend_id),
  check (user_id <> friend_id)
);

alter table public.friendships enable row level security;

drop policy if exists "friendships_select_own" on public.friendships;
create policy "friendships_select_own" on public.friendships
  for select using (auth.uid() = user_id);

drop policy if exists "friendships_delete_own" on public.friendships;
create policy "friendships_delete_own" on public.friendships
  for delete using (auth.uid() = user_id);

create or replace function public.add_friend_by_code(p_code text)
returns table(friend_id uuid, nickname text, friend_code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  target public.profiles;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select p.* into target
  from public.profiles p
  where upper(trim(p.friend_code)) = upper(trim(p_code))
  limit 1;

  if not found or target.id is null then
    raise exception 'FRIEND_NOT_FOUND';
  end if;
  if target.id = auth.uid() then
    raise exception 'SELF_FRIEND';
  end if;

  insert into public.friendships(user_id, friend_id)
  values (auth.uid(), target.id)
  on conflict do nothing;

  insert into public.friendships(user_id, friend_id)
  values (target.id, auth.uid())
  on conflict do nothing;

  return query select target.id, target.nickname, target.friend_code;
end;
$$;

create or replace function public.get_friends()
returns table(friend_id uuid, nickname text, friend_code text)
language sql
security definer
set search_path = public
as $$
  select p.id, p.nickname, p.friend_code
  from public.friendships f
  join public.profiles p on p.id = f.friend_id
  where f.user_id = auth.uid()
  order by lower(p.nickname);
$$;

create or replace function public.remove_friend(p_friend_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Revoke direct friend access in both directions before removing the
  -- friendship, otherwise an ex-friend keeps access to shared binders.
  delete from public.shared_binder_access a
  where a.source = 'friend'
    and (
      (
        a.viewer_id = p_friend_id
        and exists (
          select 1 from public.shared_binders b
          where b.id = a.shared_binder_id and b.owner_id = auth.uid()
        )
      )
      or (
        a.viewer_id = auth.uid()
        and exists (
          select 1 from public.shared_binders b
          where b.id = a.shared_binder_id and b.owner_id = p_friend_id
        )
      )
    );

  delete from public.friendships
  where (user_id = auth.uid() and friend_id = p_friend_id)
     or (user_id = p_friend_id and friend_id = auth.uid());
end;
$$;

-- ---------------------------------------------------------------------------
-- Shared binders
-- ---------------------------------------------------------------------------
create table if not exists public.shared_binders (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  owner_nickname text not null default 'Raritio hráč',
  name text not null,
  snapshot jsonb not null default '{}'::jsonb,
  card_count integer not null default 0,
  total_value numeric not null default 0,
  share_token text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.shared_binder_access (
  shared_binder_id uuid not null references public.shared_binders(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  source text not null default 'link',
  created_at timestamptz not null default now(),
  primary key (shared_binder_id, viewer_id)
);

alter table public.shared_binder_access
  add column if not exists source text not null default 'link';

alter table public.shared_binders enable row level security;
alter table public.shared_binder_access enable row level security;

drop policy if exists "shared_binders_owner_all" on public.shared_binders;
create policy "shared_binders_owner_all" on public.shared_binders
  for all using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

drop policy if exists "shared_binders_viewer_select" on public.shared_binders;
create policy "shared_binders_viewer_select" on public.shared_binders
  for select using (
    is_active and exists (
      select 1
      from public.shared_binder_access a
      where a.shared_binder_id = shared_binders.id
        and a.viewer_id = auth.uid()
    )
  );

drop policy if exists "shared_access_viewer_select" on public.shared_binder_access;
create policy "shared_access_viewer_select" on public.shared_binder_access
  for select using (auth.uid() = viewer_id);

-- Owners need their share token, but viewers must never receive it. The
-- share_token column is not granted to authenticated; only these owner-checked
-- security-definer functions expose it.
create or replace function public.get_my_shared_binders()
returns setof public.shared_binders
language sql
security definer
set search_path = public
as $$
  select *
  from public.shared_binders
  where owner_id = auth.uid()
  order by updated_at desc;
$$;

create or replace function public.get_my_shared_binder_token(p_binder_id uuid)
returns text
language sql
security definer
set search_path = public
as $$
  select share_token
  from public.shared_binders
  where id = p_binder_id and owner_id = auth.uid();
$$;

revoke all on function public.get_my_shared_binders() from public;
revoke all on function public.get_my_shared_binder_token(uuid) from public;
grant execute on function public.get_my_shared_binders() to authenticated;
grant execute on function public.get_my_shared_binder_token(uuid) to authenticated;

-- The owner policy deliberately does not query shared_binders here: that caused
-- infinite RLS recursion with the viewer policy above. Owners manage sharing
-- through binder actions; they do not need to list access rows in this beta.
drop policy if exists "shared_access_owner_select" on public.shared_binder_access;

create or replace function public.accept_shared_binder(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  binder public.shared_binders;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select * into binder
  from public.shared_binders
  where share_token = trim(p_token) and is_active = true
  limit 1;

  if not found or binder.id is null then
    raise exception 'SHARE_NOT_FOUND';
  end if;

  if binder.owner_id <> auth.uid() then
    insert into public.shared_binder_access(shared_binder_id, viewer_id)
    values (binder.id, auth.uid())
    on conflict do nothing;
  end if;

  return binder.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Direct friend sharing
-- ---------------------------------------------------------------------------
create or replace function public.set_shared_binder_friends(
  p_binder_id uuid,
  p_friend_ids uuid[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if not exists (
    select 1 from public.shared_binders b
    where b.id = p_binder_id and b.owner_id = auth.uid()
  ) then
    raise exception 'NOT_OWNER';
  end if;

  delete from public.shared_binder_access a
  where a.shared_binder_id = p_binder_id
    and a.source = 'friend'
    and not (a.viewer_id = any(coalesce(p_friend_ids, '{}'::uuid[])));

  insert into public.shared_binder_access(shared_binder_id, viewer_id, source)
  select p_binder_id, f.friend_id, 'friend'
  from public.friendships f
  where f.user_id = auth.uid()
    and f.friend_id = any(coalesce(p_friend_ids, '{}'::uuid[]))
  on conflict (shared_binder_id, viewer_id) do nothing;
end;
$$;

create or replace function public.get_shared_binder_friend_ids(p_binder_id uuid)
returns table(friend_id uuid)
language sql
security definer
set search_path = public
as $$
  select a.viewer_id
  from public.shared_binder_access a
  where a.shared_binder_id = p_binder_id
    and a.source = 'friend'
    and exists (
      select 1 from public.shared_binders b
      where b.id = p_binder_id and b.owner_id = auth.uid()
    );
$$;

-- ---------------------------------------------------------------------------
-- Card likes on shared binders
-- ---------------------------------------------------------------------------
create table if not exists public.shared_card_likes (
  shared_binder_id uuid not null references public.shared_binders(id) on delete cascade,
  card_id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (shared_binder_id, card_id, user_id)
);

alter table public.shared_card_likes enable row level security;

create or replace function public.get_shared_binder_likes(p_binder_id uuid)
returns table(card_id text, like_count bigint, liked_by_me boolean)
language sql
security definer
set search_path = public
as $$
  select
    l.card_id,
    count(*)::bigint as like_count,
    coalesce(bool_or(l.user_id = auth.uid()), false) as liked_by_me
  from public.shared_card_likes l
  where l.shared_binder_id = p_binder_id
    and exists (
      select 1 from public.shared_binders b
      where b.id = p_binder_id
        and b.is_active
        and (
          b.owner_id = auth.uid()
          or exists (
            select 1 from public.shared_binder_access a
            where a.shared_binder_id = b.id and a.viewer_id = auth.uid()
          )
        )
    )
  group by l.card_id;
$$;

create or replace function public.toggle_card_like(
  p_binder_id uuid,
  p_card_id text
)
returns table(card_id text, like_count bigint, liked_by_me boolean)
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
  has_access boolean;
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_card_id is null or trim(p_card_id) = '' then
    raise exception 'CARD_REQUIRED';
  end if;

  select exists (
    select 1 from public.shared_binders b
    where b.id = p_binder_id
      and b.is_active
      and (
        b.owner_id = viewer
        or exists (
          select 1 from public.shared_binder_access a
          where a.shared_binder_id = b.id and a.viewer_id = viewer
        )
      )
  ) into has_access;

  if not has_access then
    raise exception 'NO_ACCESS';
  end if;

  if exists (
    select 1 from public.shared_card_likes l
    where l.shared_binder_id = p_binder_id
      and l.card_id = p_card_id
      and l.user_id = viewer
  ) then
    delete from public.shared_card_likes l
    where l.shared_binder_id = p_binder_id
      and l.card_id = p_card_id
      and l.user_id = viewer;
  else
    insert into public.shared_card_likes(shared_binder_id, card_id, user_id)
    values (p_binder_id, p_card_id, viewer)
    on conflict do nothing;
  end if;

  return query
  select
    p_card_id,
    count(*)::bigint,
    coalesce(bool_or(l.user_id = viewer), false)
  from public.shared_card_likes l
  where l.shared_binder_id = p_binder_id and l.card_id = p_card_id;
end;
$$;

create or replace function public.prune_shared_card_likes(
  p_binder_id uuid,
  p_card_ids text[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if not exists (
    select 1 from public.shared_binders b
    where b.id = p_binder_id and b.owner_id = auth.uid()
  ) then
    raise exception 'NOT_OWNER';
  end if;

  delete from public.shared_card_likes l
  where l.shared_binder_id = p_binder_id
    and not (l.card_id = any(coalesce(p_card_ids, '{}'::text[])));
end;
$$;

-- ---------------------------------------------------------------------------
-- Aggregate public statistics (hidden panel)
-- ---------------------------------------------------------------------------
create or replace function public.get_public_stats()
returns jsonb
language sql
security definer
set search_path = public
as $$
  with active_profiles as (
    select p.id, p.theme
    from public.profiles p
    where exists (
      select 1 from public.shared_binders b
      where b.owner_id = p.id and b.is_active = true
    )
    or exists (
      select 1 from public.shared_card_likes l
      where l.user_id = p.id
    )
  )
  select jsonb_build_object(
    'users', (select count(*) from active_profiles),
    'themes', (
      select coalesce(jsonb_object_agg(theme, total), '{}'::jsonb)
      from (
        select theme, count(*) as total
        from active_profiles
        group by theme
      ) grouped
    ),
    'sharedBinders', (
      select count(*) from public.shared_binders where is_active = true
    ),
    'sharedCards', (
      select coalesce(sum(card_count), 0)
      from public.shared_binders
      where is_active = true
    ),
    'friends', (select count(*) / 2 from public.friendships),
    'likes', (select count(*) from public.shared_card_likes)
  );
$$;

revoke all on function public.get_public_stats() from public;
grant execute on function public.get_public_stats() to authenticated;

-- ---------------------------------------------------------------------------
-- Account deletion
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  -- Cascades remove profile, friendships, shared binders, access rows,
  -- likes and other auth-owned data.
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;

-- ---------------------------------------------------------------------------
-- Keepalive row for the GitHub Actions cron ping
-- ---------------------------------------------------------------------------
create table if not exists public.keepalive (
  id integer primary key default 1,
  last_ping timestamptz not null default now()
);

insert into public.keepalive(id)
values (1)
on conflict (id) do nothing;

alter table public.keepalive enable row level security;

drop policy if exists "keepalive_public_read" on public.keepalive;
create policy "keepalive_public_read" on public.keepalive
  for select using (true);

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch
  before update on public.profiles
  for each row execute function public.touch_updated_at();

drop trigger if exists shared_binders_touch on public.shared_binders;
create trigger shared_binders_touch
  before update on public.shared_binders
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
grant usage on schema public to anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
revoke select on public.shared_binders from authenticated;
grant select (
  id, owner_id, owner_nickname, name, snapshot, card_count, total_value,
  is_active, created_at, updated_at
) on public.shared_binders to authenticated;
grant insert, update, delete on public.shared_binders to authenticated;
grant select on public.shared_binder_access to authenticated;
grant select on public.keepalive to anon, authenticated;

revoke all on public.friendships from anon, authenticated;
grant select, delete on public.friendships to authenticated;

grant execute on function public.add_friend_by_code(text) to authenticated;
grant execute on function public.get_friends() to authenticated;
grant execute on function public.remove_friend(uuid) to authenticated;
grant execute on function public.accept_shared_binder(text) to authenticated;
grant execute on function public.set_shared_binder_friends(uuid, uuid[]) to authenticated;
grant execute on function public.get_shared_binder_friend_ids(uuid) to authenticated;
grant execute on function public.get_shared_binder_likes(uuid) to authenticated;
grant execute on function public.toggle_card_like(uuid, text) to authenticated;
grant execute on function public.prune_shared_card_likes(uuid, text[]) to authenticated;
grant execute on function public.delete_my_account() to authenticated;

revoke all on public.shared_card_likes from anon, authenticated;

-- Raritio 0.6.0 - player discovery, friend requests and profile metadata.
-- Run this in the Supabase SQL editor after the previous schema.

alter table public.profiles
  add column if not exists country_code text;
alter table public.profiles
  add column if not exists discoverable boolean not null default false;
alter table public.profiles
  add column if not exists last_active_at timestamptz not null default now();

alter table public.profiles
  drop constraint if exists profiles_country_code_check;
alter table public.profiles
  add constraint profiles_country_code_check
  check (country_code is null or country_code ~ '^[A-Z]{2}$');

create index if not exists profiles_discoverable_country_idx
  on public.profiles (discoverable, country_code, last_active_at desc);
create index if not exists profiles_nickname_lower_idx
  on public.profiles (lower(nickname));

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references auth.users(id) on delete cascade,
  to_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  unique (from_id, to_id),
  check (from_id <> to_id)
);

alter table public.friend_requests enable row level security;

drop policy if exists "friend_requests_select_own" on public.friend_requests;
create policy "friend_requests_select_own" on public.friend_requests
  for select using (auth.uid() = from_id or auth.uid() = to_id);

drop policy if exists "friend_requests_insert_own" on public.friend_requests;
create policy "friend_requests_insert_own" on public.friend_requests
  for insert with check (auth.uid() = from_id and status = 'pending');

drop policy if exists "friend_requests_update_own" on public.friend_requests;
create policy "friend_requests_update_own" on public.friend_requests
  for update using (auth.uid() = to_id)
  with check (auth.uid() = to_id);

create table if not exists public.blocked_users (
  user_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id),
  check (user_id <> blocked_id)
);

alter table public.blocked_users enable row level security;

drop policy if exists "blocked_users_select_own" on public.blocked_users;
create policy "blocked_users_select_own" on public.blocked_users
  for select using (auth.uid() = user_id);

drop policy if exists "blocked_users_delete_own" on public.blocked_users;
create policy "blocked_users_delete_own" on public.blocked_users
  for delete using (auth.uid() = user_id);

create or replace function public.touch_profile()
returns void
language sql
security definer
set search_path = public
as $$
  update public.profiles
  set last_active_at = now()
  where id = auth.uid();
$$;

create or replace function public.search_players(
  p_query text,
  p_limit integer default 20
)
returns table (
  id uuid,
  nickname text,
  country_code text,
  shared_binder_count bigint,
  is_friend boolean,
  request_pending boolean
)
language sql
security definer
set search_path = public
as $$
  with me as (
    select auth.uid() as uid, p.country_code
    from public.profiles p
    where p.id = auth.uid()
  ),
  q as (
    select lower(trim(coalesce(p_query, ''))) as query,
           upper(trim(coalesce(p_query, ''))) as code
  )
  select
    p.id,
    p.nickname,
    p.country_code,
    (select count(*) from public.shared_binders b
      where b.owner_id = p.id and b.is_active)::bigint as shared_binder_count,
    exists(
      select 1 from public.friendships f
      where f.user_id = me.uid and f.friend_id = p.id
    ) as is_friend,
    exists(
      select 1 from public.friend_requests r
      where r.status = 'pending'
        and ((r.from_id = me.uid and r.to_id = p.id)
          or (r.from_id = p.id and r.to_id = me.uid))
    ) as request_pending
  from public.profiles p
  cross join me
  cross join q
  where me.uid is not null
    and p.id <> me.uid
    and length(q.query) >= 2
    and (
      p.discoverable
      or upper(p.friend_code) = q.code
    )
    and (
      lower(p.nickname) like '%' || q.query || '%'
      or upper(p.friend_code) = q.code
    )
    and not exists (
      select 1 from public.blocked_users b
      where (b.user_id = me.uid and b.blocked_id = p.id)
         or (b.user_id = p.id and b.blocked_id = me.uid)
    )
  order by
    (upper(p.friend_code) = q.code) desc,
    (p.country_code is not null and p.country_code = me.country_code) desc,
    p.nickname
  limit greatest(1, least(coalesce(p_limit, 20), 20));
$$;

create or replace function public.get_player_suggestions(
  p_limit integer default 10
)
returns table (
  id uuid,
  nickname text,
  country_code text,
  shared_binder_count bigint,
  source text
)
language sql
security definer
set search_path = public
as $$
  with me as (
    select auth.uid() as uid, p.country_code
    from public.profiles p
    where p.id = auth.uid()
  ),
  eligible as (
    select
      p.id,
      p.nickname,
      p.country_code,
      p.last_active_at,
      (select count(*) from public.shared_binders b
        where b.owner_id = p.id and b.is_active)::bigint as shared_binder_count
    from public.profiles p
    cross join me
    where me.uid is not null
      and p.id <> me.uid
      and p.discoverable
      and (
        p.last_active_at > now() - interval '180 days'
        or exists (select 1 from public.shared_binders b
          where b.owner_id = p.id and b.is_active)
        or exists (select 1 from public.shared_card_likes l
          where l.user_id = p.id)
      )
      and not exists (
        select 1 from public.friendships f
        where f.user_id = me.uid and f.friend_id = p.id
      )
      and not exists (
        select 1 from public.friend_requests r
        where r.status = 'pending'
          and ((r.from_id = me.uid and r.to_id = p.id)
            or (r.from_id = p.id and r.to_id = me.uid))
      )
      and not exists (
        select 1 from public.blocked_users b
        where (b.user_id = me.uid and b.blocked_id = p.id)
           or (b.user_id = p.id and b.blocked_id = me.uid)
      )
  ),
  country_pool as (
    select e.*, 'country'::text as source
    from eligible e
    cross join me
    where me.country_code is not null
      and e.country_code = me.country_code
    order by e.last_active_at desc, random()
    limit 20
  ),
  global_pool as (
    select e.*, 'global'::text as source
    from eligible e
    where not exists (
      select 1 from country_pool c where c.id = e.id
    )
    order by random()
    limit 20
  )
  select id, nickname, country_code, shared_binder_count, source
  from (
    select * from country_pool
    union all
    select * from global_pool
  ) combined
  order by (source = 'country') desc, last_active_at desc
  limit greatest(1, least(coalesce(p_limit, 10), 10));
$$;

create or replace function public.get_friend_requests()
returns table (
  id uuid,
  from_id uuid,
  nickname text,
  country_code text,
  created_at timestamptz
)
language sql
security definer
set search_path = public
as $$
  select r.id, r.from_id, p.nickname, p.country_code, r.created_at
  from public.friend_requests r
  join public.profiles p on p.id = r.from_id
  where r.to_id = auth.uid() and r.status = 'pending'
  order by r.created_at desc;
$$;

create or replace function public.send_friend_request(p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  me uuid := auth.uid();
  target public.profiles;
  reverse_request public.friend_requests;
begin
  if me is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_user_id = me then
    raise exception 'SELF_FRIEND';
  end if;

  select * into target
  from public.profiles
  where id = p_user_id
  limit 1;
  if not found or target.id is null then
    raise exception 'PLAYER_NOT_FOUND';
  end if;

  if exists (
    select 1 from public.blocked_users b
    where (b.user_id = me and b.blocked_id = p_user_id)
       or (b.user_id = p_user_id and b.blocked_id = me)
  ) then
    raise exception 'BLOCKED';
  end if;

  if exists (
    select 1 from public.friendships f
    where f.user_id = me and f.friend_id = p_user_id
  ) then
    raise exception 'ALREADY_FRIENDS';
  end if;

  select * into reverse_request
  from public.friend_requests
  where from_id = p_user_id and to_id = me and status = 'pending'
  limit 1;

  if found then
    update public.friend_requests
    set status = 'accepted', responded_at = now()
    where id = reverse_request.id;
    insert into public.friendships(user_id, friend_id) values (me, p_user_id)
      on conflict do nothing;
    insert into public.friendships(user_id, friend_id) values (p_user_id, me)
      on conflict do nothing;
    return 'accepted';
  end if;

  insert into public.friend_requests(from_id, to_id, status)
  values (me, p_user_id, 'pending')
  on conflict (from_id, to_id) do update
    set status = 'pending', created_at = now(), responded_at = null;

  return 'pending';
end;
$$;

create or replace function public.respond_friend_request(
  p_request_id uuid,
  p_accept boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  request public.friend_requests;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select * into request
  from public.friend_requests
  where id = p_request_id and to_id = auth.uid() and status = 'pending'
  limit 1;
  if not found or request.id is null then
    raise exception 'REQUEST_NOT_FOUND';
  end if;

  update public.friend_requests
  set status = case when p_accept then 'accepted' else 'declined' end,
      responded_at = now()
  where id = request.id;

  if p_accept then
    insert into public.friendships(user_id, friend_id)
      values (request.from_id, request.to_id) on conflict do nothing;
    insert into public.friendships(user_id, friend_id)
      values (request.to_id, request.from_id) on conflict do nothing;
  end if;
end;
$$;

create or replace function public.block_player(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'SELF_BLOCK';
  end if;

  insert into public.blocked_users(user_id, blocked_id)
  values (auth.uid(), p_user_id)
  on conflict do nothing;

  delete from public.friendships
  where (user_id = auth.uid() and friend_id = p_user_id)
     or (user_id = p_user_id and friend_id = auth.uid());

  update public.friend_requests
  set status = 'declined', responded_at = now()
  where status = 'pending'
    and ((from_id = auth.uid() and to_id = p_user_id)
      or (from_id = p_user_id and to_id = auth.uid()));
end;
$$;

create or replace function public.unblock_player(p_user_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.blocked_users
  where user_id = auth.uid() and blocked_id = p_user_id;
$$;

-- Keep code-based friend adding as an immediate invitation.
create or replace function public.add_friend_by_code(p_code text)
returns table(friend_id uuid, nickname text, friend_code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  target public.profiles;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select p.* into target
  from public.profiles p
  where upper(trim(p.friend_code)) = upper(trim(p_code))
  limit 1;

  if not found or target.id is null then
    raise exception 'FRIEND_NOT_FOUND';
  end if;
  if target.id = auth.uid() then
    raise exception 'SELF_FRIEND';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.user_id = auth.uid() and b.blocked_id = target.id)
       or (b.user_id = target.id and b.blocked_id = auth.uid())
  ) then
    raise exception 'BLOCKED';
  end if;

  delete from public.friend_requests
  where status = 'pending'
    and ((from_id = auth.uid() and to_id = target.id)
      or (from_id = target.id and to_id = auth.uid()));

  insert into public.friendships(user_id, friend_id)
  values (auth.uid(), target.id) on conflict do nothing;
  insert into public.friendships(user_id, friend_id)
  values (target.id, auth.uid()) on conflict do nothing;

  return query select target.id, target.nickname, target.friend_code;
end;
$$;

revoke all on function public.touch_profile() from public;
revoke all on function public.search_players(text, integer) from public;
revoke all on function public.get_player_suggestions(integer) from public;
revoke all on function public.get_friend_requests() from public;
revoke all on function public.send_friend_request(uuid) from public;
revoke all on function public.respond_friend_request(uuid, boolean) from public;
revoke all on function public.block_player(uuid) from public;
revoke all on function public.unblock_player(uuid) from public;

grant execute on function public.touch_profile() to authenticated;
grant execute on function public.search_players(text, integer) to authenticated;
grant execute on function public.get_player_suggestions(integer) to authenticated;
grant execute on function public.get_friend_requests() to authenticated;
grant execute on function public.send_friend_request(uuid) to authenticated;
grant execute on function public.respond_friend_request(uuid, boolean) to authenticated;
grant execute on function public.block_player(uuid) to authenticated;
grant execute on function public.unblock_player(uuid) to authenticated;

-- Raritio 0.6.1 - card interests ("Záujem"), short messages and in-app notifications.
-- Run this in the Supabase SQL editor after 2026-12-13_player_discovery.sql.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.shared_card_interests (
  id uuid primary key default gen_random_uuid(),
  shared_binder_id uuid not null references public.shared_binders(id) on delete cascade,
  card_id text not null,
  card_name text not null default '',
  seeker_id uuid not null references auth.users(id) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'open'
    check (status in ('open', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  unique (shared_binder_id, card_id, seeker_id),
  check (seeker_id <> owner_id)
);

create index if not exists shared_card_interests_owner_idx
  on public.shared_card_interests (owner_id, last_message_at desc);
create index if not exists shared_card_interests_seeker_idx
  on public.shared_card_interests (seeker_id, last_message_at desc);

create table if not exists public.shared_card_interest_messages (
  id uuid primary key default gen_random_uuid(),
  interest_id uuid not null
    references public.shared_card_interests(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 400),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists shared_card_interest_messages_idx
  on public.shared_card_interest_messages (interest_id, created_at);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  type text not null check (
    type in (
      'like',
      'interest',
      'message',
      'interest_answer',
      'friend_request',
      'friend_accepted'
    )
  ),
  actor_id uuid references auth.users(id) on delete set null,
  actor_nickname text not null default '',
  binder_id uuid,
  binder_name text not null default '',
  card_id text,
  card_name text not null default '',
  interest_id uuid,
  body text not null default '',
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists notifications_user_idx
  on public.notifications (user_id, created_at desc);

alter table public.shared_card_interests enable row level security;
alter table public.shared_card_interest_messages enable row level security;
alter table public.notifications enable row level security;

-- Everything goes through SECURITY DEFINER functions below.
revoke all on public.shared_card_interests from anon, authenticated;
revoke all on public.shared_card_interest_messages from anon, authenticated;
revoke all on public.notifications from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------
create or replace function public.player_nickname(p_user_id uuid)
returns text
language sql
security definer
set search_path = public
as $$
  select coalesce(
    (select nullif(btrim(p.nickname), '') from public.profiles p where p.id = p_user_id),
    'Hráč'
  );
$$;

create or replace function public.push_notification(
  p_user_id uuid,
  p_type text,
  p_actor_id uuid,
  p_actor_nickname text,
  p_binder_id uuid,
  p_binder_name text,
  p_card_id text,
  p_card_name text,
  p_interest_id uuid,
  p_body text
)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.notifications(
    user_id, type, actor_id, actor_nickname, binder_id, binder_name,
    card_id, card_name, interest_id, body
  )
  select
    p_user_id,
    p_type,
    p_actor_id,
    coalesce(p_actor_nickname, ''),
    p_binder_id,
    coalesce(p_binder_name, ''),
    p_card_id,
    coalesce(p_card_name, ''),
    p_interest_id,
    coalesce(p_body, '')
  where p_user_id is not null
    and (p_actor_id is null or p_actor_id <> p_user_id);
$$;

create or replace function public.viewer_has_binder_access(
  p_binder_id uuid,
  p_viewer uuid
)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.shared_binders b
    where b.id = p_binder_id
      and b.is_active
      and (
        b.owner_id = p_viewer
        or exists (
          select 1 from public.shared_binder_access a
          where a.shared_binder_id = b.id and a.viewer_id = p_viewer
        )
      )
  );
$$;

-- ---------------------------------------------------------------------------
-- Notification triggers
-- ---------------------------------------------------------------------------
create or replace function public.notify_card_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  binder_owner uuid;
  binder_name text;
  card_name text;
begin
  select b.owner_id, b.name into binder_owner, binder_name
  from public.shared_binders b
  where b.id = new.shared_binder_id;

  if binder_owner is null or binder_owner = new.user_id then
    return new;
  end if;

  select coalesce(elem ->> 'name', '') into card_name
  from public.shared_binders b,
       jsonb_array_elements(coalesce(b.snapshot -> 'cards', '[]'::jsonb)) elem
  where b.id = new.shared_binder_id
    and elem ->> 'id' = new.card_id
  limit 1;

  -- One unread like notification per person and card is enough.
  delete from public.notifications n
  where n.user_id = binder_owner
    and n.type = 'like'
    and n.actor_id = new.user_id
    and n.binder_id = new.shared_binder_id
    and n.card_id = new.card_id
    and n.read_at is null;

  perform public.push_notification(
    binder_owner, 'like', new.user_id, public.player_nickname(new.user_id),
    new.shared_binder_id, coalesce(binder_name, 'Balík'),
    new.card_id, coalesce(card_name, ''), null, ''
  );
  return new;
end;
$$;

create or replace function public.clear_card_like_notification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.notifications n
  where n.type = 'like'
    and n.actor_id = old.user_id
    and n.binder_id = old.shared_binder_id
    and n.card_id = old.card_id
    and n.read_at is null;
  return old;
end;
$$;

drop trigger if exists shared_card_likes_notify on public.shared_card_likes;
create trigger shared_card_likes_notify
  after insert on public.shared_card_likes
  for each row execute function public.notify_card_like();

drop trigger if exists shared_card_likes_unnotify on public.shared_card_likes;
create trigger shared_card_likes_unnotify
  after delete on public.shared_card_likes
  for each row execute function public.clear_card_like_notification();

create or replace function public.notify_friend_request()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status <> 'pending' then
    return new;
  end if;

  delete from public.notifications n
  where n.user_id = new.to_id
    and n.type = 'friend_request'
    and n.actor_id = new.from_id
    and n.read_at is null;

  perform public.push_notification(
    new.to_id, 'friend_request', new.from_id,
    public.player_nickname(new.from_id),
    null, '', null, '', null, ''
  );
  return new;
end;
$$;

create or replace function public.notify_friend_request_answer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.status = new.status or new.status <> 'accepted' then
    return new;
  end if;

  perform public.push_notification(
    new.from_id, 'friend_accepted', new.to_id,
    public.player_nickname(new.to_id),
    null, '', null, '', null, ''
  );
  return new;
end;
$$;

drop trigger if exists friend_requests_notify on public.friend_requests;
create trigger friend_requests_notify
  after insert on public.friend_requests
  for each row execute function public.notify_friend_request();

drop trigger if exists friend_requests_answer_notify on public.friend_requests;
create trigger friend_requests_answer_notify
  after update of status on public.friend_requests
  for each row execute function public.notify_friend_request_answer();

-- ---------------------------------------------------------------------------
-- Card interests
-- ---------------------------------------------------------------------------
create or replace function public.send_card_interest(
  p_binder_id uuid,
  p_card_id text,
  p_card_name text default '',
  p_message text default ''
)
returns table (interest_id uuid, interest_status text, was_created boolean)
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
  target public.shared_binders;
  existing public.shared_card_interests;
  clean_message text := left(btrim(coalesce(p_message, '')), 400);
  actor text;
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_card_id is null or btrim(p_card_id) = '' then
    raise exception 'CARD_REQUIRED';
  end if;

  select b.* into target
  from public.shared_binders b
  where b.id = p_binder_id
    and public.viewer_has_binder_access(b.id, viewer)
  limit 1;

  if not found or target.id is null then
    raise exception 'NO_ACCESS';
  end if;
  if target.owner_id = viewer then
    raise exception 'OWN_BINDER';
  end if;

  select i.* into existing
  from public.shared_card_interests i
  where i.shared_binder_id = p_binder_id
    and i.card_id = p_card_id
    and i.seeker_id = viewer
  limit 1;

  if found then
    if clean_message <> '' then
      insert into public.shared_card_interest_messages(interest_id, sender_id, body)
      values (existing.id, viewer, clean_message);
      update public.shared_card_interests
      set last_message_at = now(), updated_at = now()
      where id = existing.id;
      perform public.push_notification(
        existing.owner_id, 'message', viewer,
        public.player_nickname(viewer),
        existing.shared_binder_id, target.name,
        existing.card_id, existing.card_name, existing.id, clean_message
      );
    end if;
    return query select existing.id, existing.status, false;
    return;
  end if;

  insert into public.shared_card_interests(
    shared_binder_id, card_id, card_name, seeker_id, owner_id
  )
  values (
    p_binder_id, p_card_id, left(coalesce(p_card_name, ''), 160),
    viewer, target.owner_id
  )
  returning * into existing;

  if clean_message <> '' then
    insert into public.shared_card_interest_messages(interest_id, sender_id, body)
    values (existing.id, viewer, clean_message);
  end if;

  actor := public.player_nickname(viewer);

  perform public.push_notification(
    target.owner_id, 'interest', viewer, actor,
    p_binder_id, target.name, p_card_id, existing.card_name,
    existing.id, clean_message
  );

  return query select existing.id, existing.status, true;
end;
$$;

create or replace function public.send_interest_message(
  p_interest_id uuid,
  p_body text
)
returns table (message_id uuid, sent_at timestamptz)
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
  target public.shared_card_interests;
  clean_body text := left(btrim(coalesce(p_body, '')), 400);
  counterpart uuid;
  binder_name text;
  message uuid;
  sent timestamptz;
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if clean_body = '' then
    raise exception 'MESSAGE_REQUIRED';
  end if;

  select i.* into target
  from public.shared_card_interests i
  where i.id = p_interest_id
    and (i.owner_id = viewer or i.seeker_id = viewer)
  limit 1;

  if not found or target.id is null then
    raise exception 'INTEREST_NOT_FOUND';
  end if;

  counterpart := case
    when target.owner_id = viewer then target.seeker_id
    else target.owner_id
  end;

  insert into public.shared_card_interest_messages(interest_id, sender_id, body)
  values (target.id, viewer, clean_body)
  returning id, created_at into message, sent;

  update public.shared_card_interests
  set last_message_at = sent, updated_at = now()
  where id = target.id;

  select b.name into binder_name
  from public.shared_binders b
  where b.id = target.shared_binder_id;

  perform public.push_notification(
    counterpart, 'message', viewer, public.player_nickname(viewer),
    target.shared_binder_id, coalesce(binder_name, 'Balík'),
    target.card_id, target.card_name, target.id, clean_body
  );

  return query select message, sent;
end;
$$;

create or replace function public.respond_card_interest(
  p_interest_id uuid,
  p_accept boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
  target public.shared_card_interests;
  binder_name text;
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  select i.* into target
  from public.shared_card_interests i
  where i.id = p_interest_id and i.owner_id = viewer
  limit 1;

  if not found or target.id is null then
    raise exception 'INTEREST_NOT_FOUND';
  end if;

  update public.shared_card_interests
  set status = case when p_accept then 'accepted' else 'declined' end,
      updated_at = now()
  where id = target.id;

  select b.name into binder_name
  from public.shared_binders b
  where b.id = target.shared_binder_id;

  perform public.push_notification(
    target.seeker_id, 'interest_answer', viewer,
    public.player_nickname(viewer),
    target.shared_binder_id, coalesce(binder_name, 'Balík'),
    target.card_id, target.card_name, target.id,
    case when p_accept then 'accepted' else 'declined' end
  );
end;
$$;

create or replace function public.get_card_interest(p_interest_id uuid)
returns table (
  interest_id uuid,
  binder_id uuid,
  binder_name text,
  card_id text,
  card_name text,
  status text,
  is_owner boolean,
  owner_id uuid,
  owner_nickname text,
  seeker_id uuid,
  seeker_nickname text,
  last_message_at timestamptz,
  created_at timestamptz,
  unread_count integer
)
language sql
security definer
set search_path = public
as $$
  select
    i.id,
    i.shared_binder_id,
    coalesce(b.name, 'Balík'),
    i.card_id,
    i.card_name,
    i.status,
    i.owner_id = auth.uid(),
    i.owner_id,
    public.player_nickname(i.owner_id),
    i.seeker_id,
    public.player_nickname(i.seeker_id),
    i.last_message_at,
    i.created_at,
    (
      select count(*)::integer
      from public.shared_card_interest_messages m
      where m.interest_id = i.id
        and m.sender_id <> auth.uid()
        and m.read_at is null
    )
  from public.shared_card_interests i
  left join public.shared_binders b on b.id = i.shared_binder_id
  where i.id = p_interest_id
    and (i.owner_id = auth.uid() or i.seeker_id = auth.uid());
$$;

create or replace function public.get_card_interest_messages(p_interest_id uuid)
returns table (
  message_id uuid,
  sender_id uuid,
  sender_nickname text,
  body text,
  created_at timestamptz,
  is_mine boolean
)
language sql
security definer
set search_path = public
as $$
  select
    m.id,
    m.sender_id,
    public.player_nickname(m.sender_id),
    m.body,
    m.created_at,
    m.sender_id = auth.uid()
  from public.shared_card_interest_messages m
  where m.interest_id = p_interest_id
    and exists (
      select 1 from public.shared_card_interests i
      where i.id = m.interest_id
        and (i.owner_id = auth.uid() or i.seeker_id = auth.uid())
    )
  order by m.created_at asc;
$$;

create or replace function public.get_my_card_interests()
returns table (
  interest_id uuid,
  binder_id uuid,
  binder_name text,
  card_id text,
  card_name text,
  status text,
  is_owner boolean,
  counterpart_id uuid,
  counterpart_nickname text,
  last_message text,
  last_message_at timestamptz,
  created_at timestamptz,
  unread_count integer
)
language sql
security definer
set search_path = public
as $$
  select
    i.id,
    i.shared_binder_id,
    coalesce(b.name, 'Balík'),
    i.card_id,
    i.card_name,
    i.status,
    i.owner_id = auth.uid(),
    case when i.owner_id = auth.uid() then i.seeker_id else i.owner_id end,
    public.player_nickname(
      case when i.owner_id = auth.uid() then i.seeker_id else i.owner_id end
    ),
    coalesce((
      select m.body
      from public.shared_card_interest_messages m
      where m.interest_id = i.id
      order by m.created_at desc
      limit 1
    ), ''),
    i.last_message_at,
    i.created_at,
    (
      select count(*)::integer
      from public.shared_card_interest_messages m
      where m.interest_id = i.id
        and m.sender_id <> auth.uid()
        and m.read_at is null
    )
  from public.shared_card_interests i
  left join public.shared_binders b on b.id = i.shared_binder_id
  where i.owner_id = auth.uid() or i.seeker_id = auth.uid()
  order by i.last_message_at desc;
$$;

create or replace function public.get_binder_card_interests(p_binder_id uuid)
returns table (
  interest_id uuid,
  card_id text,
  card_name text,
  seeker_id uuid,
  seeker_nickname text,
  status text,
  last_message text,
  last_message_at timestamptz,
  created_at timestamptz,
  unread_count integer
)
language sql
security definer
set search_path = public
as $$
  select
    i.id,
    i.card_id,
    i.card_name,
    i.seeker_id,
    public.player_nickname(i.seeker_id),
    i.status,
    coalesce((
      select m.body
      from public.shared_card_interest_messages m
      where m.interest_id = i.id
      order by m.created_at desc
      limit 1
    ), ''),
    i.last_message_at,
    i.created_at,
    (
      select count(*)::integer
      from public.shared_card_interest_messages m
      where m.interest_id = i.id
        and m.sender_id <> auth.uid()
        and m.read_at is null
    )
  from public.shared_card_interests i
  where i.shared_binder_id = p_binder_id
    and i.owner_id = auth.uid()
  order by i.last_message_at desc;
$$;

create or replace function public.get_shared_binder_interest_markers(
  p_binder_id uuid
)
returns table (
  card_id text,
  seeker_count bigint,
  pending_count bigint,
  my_status text,
  my_interest_id uuid
)
language sql
security definer
set search_path = public
as $$
  select
    i.card_id,
    count(*)::bigint as seeker_count,
    count(*) filter (where i.status = 'open')::bigint as pending_count,
    (
      select i2.status
      from public.shared_card_interests i2
      where i2.shared_binder_id = p_binder_id
        and i2.card_id = i.card_id
        and i2.seeker_id = auth.uid()
      limit 1
    ) as my_status,
    (
      select i2.id
      from public.shared_card_interests i2
      where i2.shared_binder_id = p_binder_id
        and i2.card_id = i.card_id
        and i2.seeker_id = auth.uid()
      limit 1
    ) as my_interest_id
  from public.shared_card_interests i
  where i.shared_binder_id = p_binder_id
    and public.viewer_has_binder_access(p_binder_id, auth.uid())
  group by i.card_id;
$$;

create or replace function public.mark_interest_read(p_interest_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if not exists (
    select 1 from public.shared_card_interests i
    where i.id = p_interest_id
      and (i.owner_id = viewer or i.seeker_id = viewer)
  ) then
    raise exception 'INTEREST_NOT_FOUND';
  end if;

  update public.shared_card_interest_messages m
  set read_at = now()
  where m.interest_id = p_interest_id
    and m.sender_id <> viewer
    and m.read_at is null;

  update public.notifications n
  set read_at = now()
  where n.user_id = viewer
    and n.interest_id = p_interest_id
    and n.read_at is null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Notification inbox
-- ---------------------------------------------------------------------------
create or replace function public.get_notifications(p_limit integer default 60)
returns table (
  notification_id uuid,
  type text,
  actor_id uuid,
  actor_nickname text,
  binder_id uuid,
  binder_name text,
  card_id text,
  card_name text,
  interest_id uuid,
  body text,
  created_at timestamptz,
  read_at timestamptz
)
language sql
security definer
set search_path = public
as $$
  select
    n.id,
    n.type,
    n.actor_id,
    n.actor_nickname,
    n.binder_id,
    n.binder_name,
    n.card_id,
    n.card_name,
    n.interest_id,
    n.body,
    n.created_at,
    n.read_at
  from public.notifications n
  where n.user_id = auth.uid()
  order by n.created_at desc
  limit greatest(1, least(coalesce(p_limit, 60), 200));
$$;

create or replace function public.get_unread_notification_count()
returns integer
language sql
security definer
set search_path = public
as $$
  select count(*)::integer
  from public.notifications n
  where n.user_id = auth.uid() and n.read_at is null;
$$;

create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  viewer uuid := auth.uid();
begin
  if viewer is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if p_ids is null or cardinality(p_ids) = 0 then
    update public.notifications
    set read_at = now()
    where user_id = viewer and read_at is null;
  else
    update public.notifications
    set read_at = now()
    where user_id = viewer
      and read_at is null
      and id = any(p_ids);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------
revoke all on function public.player_nickname(uuid) from public;
revoke all on function public.push_notification(uuid, text, uuid, text, uuid, text, text, text, uuid, text) from public;
revoke all on function public.viewer_has_binder_access(uuid, uuid) from public;
revoke all on function public.notify_card_like() from public;
revoke all on function public.clear_card_like_notification() from public;
revoke all on function public.notify_friend_request() from public;
revoke all on function public.notify_friend_request_answer() from public;
revoke all on function public.send_card_interest(uuid, text, text, text) from public;
revoke all on function public.send_interest_message(uuid, text) from public;
revoke all on function public.respond_card_interest(uuid, boolean) from public;
revoke all on function public.get_card_interest(uuid) from public;
revoke all on function public.get_card_interest_messages(uuid) from public;
revoke all on function public.get_my_card_interests() from public;
revoke all on function public.get_binder_card_interests(uuid) from public;
revoke all on function public.get_shared_binder_interest_markers(uuid) from public;
revoke all on function public.mark_interest_read(uuid) from public;
revoke all on function public.get_notifications(integer) from public;
revoke all on function public.get_unread_notification_count() from public;
revoke all on function public.mark_notifications_read(uuid[]) from public;

grant execute on function public.send_card_interest(uuid, text, text, text) to authenticated;
grant execute on function public.send_interest_message(uuid, text) to authenticated;
grant execute on function public.respond_card_interest(uuid, boolean) to authenticated;
grant execute on function public.get_card_interest(uuid) to authenticated;
grant execute on function public.get_card_interest_messages(uuid) to authenticated;
grant execute on function public.get_my_card_interests() to authenticated;
grant execute on function public.get_binder_card_interests(uuid) to authenticated;
grant execute on function public.get_shared_binder_interest_markers(uuid) to authenticated;
grant execute on function public.mark_interest_read(uuid) to authenticated;
grant execute on function public.get_notifications(integer) to authenticated;
grant execute on function public.get_unread_notification_count() to authenticated;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- One-time data migration
-- ---------------------------------------------------------------------------
-- Profiles created before player discovery existed are hidden by default.
-- Make them findable now; everyone can still switch it off in their profile.
-- Existing players also get the default country (Slovensko = 'SK').
-- This block is meant to run once.
update public.profiles
set discoverable = true,
    updated_at = now()
where discoverable = false;

update public.profiles
set country_code = 'SK',
    updated_at = now()
where country_code is null;

-- ===========================================================================
-- Raritio 0.9.4 - binder transfer (Poslať balík)
-- ===========================================================================
-- Raritio 0.9.4 - "Poslať balík" (private one-time binder transfer).
--
-- Sender sends a snapshot of a binder as a code / QR / link, or directly to
-- Raritio friends. The transferred binder has no owner, no sender nickname
-- and no likes. The recipient gets a normal local binder.
--
-- Run this in the Supabase SQL editor after 2026-12-13_interest_notifications.sql.

-- ---------------------------------------------------------------------------
-- Notifications: new type + transfer token
-- ---------------------------------------------------------------------------
alter table public.notifications add column if not exists transfer_token text;

alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications add constraint notifications_type_check
  check (
    type in (
      'like',
      'interest',
      'message',
      'interest_answer',
      'friend_request',
      'friend_accepted',
      'binder_transfer'
    )
  );

-- ---------------------------------------------------------------------------
-- Transfers (no sender columns on purpose)
-- ---------------------------------------------------------------------------
create table if not exists public.binder_transfers (
  id uuid primary key default gen_random_uuid(),
  transfer_token text not null unique,
  name text not null default 'Balík',
  snapshot jsonb not null default '{}'::jsonb,
  card_count integer not null default 0,
  total_value numeric not null default 0,
  expires_at timestamptz not null default (now() + interval '7 days'),
  claimed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists binder_transfers_expires_idx
  on public.binder_transfers (expires_at);

alter table public.binder_transfers enable row level security;
revoke all on public.binder_transfers from anon, authenticated;

create or replace function public.normalize_binder_transfer_token(p_token text)
returns text
language sql
immutable
as $$
  select upper(regexp_replace(coalesce(p_token, ''), '[^0-9A-Za-z]', '', 'g'));
$$;

create or replace function public.create_binder_transfer(
  p_name text,
  p_snapshot jsonb,
  p_card_count integer default 0,
  p_total_value numeric default 0
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_token text;
  v_name text := coalesce(nullif(btrim(p_name), ''), 'Balík');
  v_attempt integer;
begin
  if auth.uid() is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_snapshot is null or jsonb_typeof(p_snapshot) <> 'object' then
    raise exception 'INVALID_SNAPSHOT';
  end if;
  if pg_column_size(p_snapshot) > 3 * 1024 * 1024 then
    raise exception 'SNAPSHOT_TOO_LARGE';
  end if;

  delete from public.binder_transfers where expires_at < now();

  for v_attempt in 1..8 loop
    v_token := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
    begin
      insert into public.binder_transfers(
        transfer_token, name, snapshot, card_count, total_value
      ) values (
        v_token,
        v_name,
        p_snapshot,
        greatest(0, coalesce(p_card_count, 0)),
        coalesce(p_total_value, 0)
      );
      return v_token;
    exception when unique_violation then
      -- Extremely unlikely; try another token.
    end;
  end loop;
  raise exception 'TRANSFER_CREATE_FAILED';
end;
$$;

revoke all on function public.normalize_binder_transfer_token(text) from public;
revoke all on function public.create_binder_transfer(text, jsonb, integer, numeric) from public;
grant execute on function public.create_binder_transfer(text, jsonb, integer, numeric) to authenticated;

-- Preview without consuming the one-time transfer.
create or replace function public.get_binder_transfer(p_token text)
returns table (
  name text,
  snapshot jsonb,
  card_count integer,
  total_value numeric,
  expires_at timestamptz
)
language sql
security definer
set search_path = public
as $$
  select t.name, t.snapshot, t.card_count, t.total_value, t.expires_at
  from public.binder_transfers t
  where t.transfer_token = public.normalize_binder_transfer_token(p_token)
    and t.claimed_at is null
    and t.expires_at > now()
  limit 1;
$$;

revoke all on function public.get_binder_transfer(text) from public;
grant execute on function public.get_binder_transfer(text) to authenticated;

-- Atomically claim the transfer. The second concurrent claim gets no row.
create or replace function public.claim_binder_transfer(p_token text)
returns table (
  name text,
  snapshot jsonb,
  card_count integer,
  total_value numeric
)
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  update public.binder_transfers t
  set claimed_at = now()
  where t.transfer_token = public.normalize_binder_transfer_token(p_token)
    and t.claimed_at is null
    and t.expires_at > now()
  returning t.name, t.snapshot, t.card_count, t.total_value;
end;
$$;

revoke all on function public.claim_binder_transfer(text) from public;
grant execute on function public.claim_binder_transfer(text) to authenticated;

-- Send a separate one-time copy to each selected Raritio friend and create an
-- in-app notification without any actor/sender information.
create or replace function public.send_binder_transfer_to_friends(
  p_name text,
  p_snapshot jsonb,
  p_card_count integer default 0,
  p_total_value numeric default 0,
  p_friend_ids uuid[] default '{}'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_friend uuid;
  v_token text;
  v_sent integer := 0;
  v_name text := coalesce(nullif(btrim(p_name), ''), 'Balík');
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED';
  end if;
  if p_friend_ids is null then
    return 0;
  end if;

  foreach v_friend in array p_friend_ids loop
    if v_friend is null or v_friend = v_uid then
      continue;
    end if;
    if not exists (
      select 1 from public.friendships f
      where (f.user_id = v_uid and f.friend_id = v_friend)
         or (f.user_id = v_friend and f.friend_id = v_uid)
    ) then
      continue;
    end if;

    v_token := public.create_binder_transfer(
      v_name, p_snapshot, p_card_count, p_total_value
    );

    insert into public.notifications(
      user_id, type, actor_id, actor_nickname, binder_name, body, transfer_token
    ) values (
      v_friend, 'binder_transfer', null, '', v_name, '', v_token
    );
    v_sent := v_sent + 1;
  end loop;

  return v_sent;
end;
$$;

revoke all on function public.send_binder_transfer_to_friends(text, jsonb, integer, numeric, uuid[]) from public;
grant execute on function public.send_binder_transfer_to_friends(text, jsonb, integer, numeric, uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- Notification inbox: include transfer_token
-- ---------------------------------------------------------------------------
drop function if exists public.get_notifications(integer);
create or replace function public.get_notifications(p_limit integer default 60)
returns table (
  notification_id uuid,
  type text,
  actor_id uuid,
  actor_nickname text,
  binder_id uuid,
  binder_name text,
  card_id text,
  card_name text,
  interest_id uuid,
  body text,
  transfer_token text,
  created_at timestamptz,
  read_at timestamptz
)
language sql
security definer
set search_path = public
as $$
  select
    n.id,
    n.type,
    n.actor_id,
    n.actor_nickname,
    n.binder_id,
    n.binder_name,
    n.card_id,
    n.card_name,
    n.interest_id,
    n.body,
    n.transfer_token,
    n.created_at,
    n.read_at
  from public.notifications n
  where n.user_id = auth.uid()
  order by n.created_at desc
  limit greatest(1, least(coalesce(p_limit, 60), 200));
$$;

revoke all on function public.get_notifications(integer) from public;
grant execute on function public.get_notifications(integer) to authenticated;

