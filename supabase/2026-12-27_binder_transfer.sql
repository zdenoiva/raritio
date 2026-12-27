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
