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
