-- Raritio 1.0.6 - oprava upozornení na žiadosti o kamarátstvo.
--
-- Prečo: trigger na friend_requests vzniká v migrácii 0.6.1
-- (2026-12-13_interest_notifications.sql), ale tabuľku friend_requests vytvára
-- migrácia 0.6.0 (2026-12-13_player_discovery.sql). Ak sa 0.6.1 spustila pred
-- 0.6.0, trigger sa nevytvoril a žiadosť o kamarátstvo nepridala žiadne
-- upozornenie (zvonec zostal bez červeného čísla).
--
-- Tento skript je idempotentný: dá sa bezpečne spustiť aj opakovane.
-- Spusti ho v Supabase SQL Editore.

do $$
begin
  if to_regclass('public.friend_requests') is null then
    raise exception 'Chýba tabuľka public.friend_requests – najprv spusti supabase/2026-12-13_player_discovery.sql.';
  end if;
  if to_regclass('public.notifications') is null then
    raise exception 'Chýba tabuľka public.notifications – najprv spusti supabase/2026-12-13_interest_notifications.sql.';
  end if;
  if to_regprocedure('public.push_notification(uuid,text,uuid,text,uuid,text,text,text,uuid,text)') is null then
    raise exception 'Chýba funkcia public.push_notification – najprv spusti supabase/2026-12-13_interest_notifications.sql.';
  end if;
end $$;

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

revoke all on function public.notify_friend_request() from public;
revoke all on function public.notify_friend_request_answer() from public;
revoke all on function public.push_notification(uuid, text, uuid, text, uuid, text, text, text, uuid, text) from public;

-- Kontrola: oba triggery musia byť v zozname.
select tgname
from pg_trigger
where tgrelid = 'public.friend_requests'::regclass
  and not tgisinternal
  and tgname in ('friend_requests_notify', 'friend_requests_answer_notify')
order by tgname;
