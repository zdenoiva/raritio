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
