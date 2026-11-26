alter table public.rooms add column if not exists game_ends_at timestamptz;

create or replace function public.start_room(p_code text, p_allow_bots boolean default false)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  room public.rooms;
begin
  select * into room from public.rooms where code = upper(p_code) for update;
  if not found or room.host_id is distinct from auth.uid() then
    raise exception 'forbidden';
  end if;
  if room.status <> 'waiting' then raise exception 'room_not_waiting'; end if;
  if jsonb_array_length(room.seats) <> 4 or exists (
    select 1 from jsonb_array_elements(room.seats) as seat
    where seat->>'id' is null or coalesce((seat->>'bot')::boolean, false)
  ) then raise exception 'seats_not_full'; end if;
  update public.rooms set status = 'playing',
    game_ends_at = now() + make_interval(mins => greatest(1, room.stake_points / 500) * 20)
    where code = room.code;
end $$;

revoke execute on function public.start_room(text, boolean) from public, anon;
grant execute on function public.start_room(text, boolean) to authenticated, service_role;
revoke execute on function public.set_seat_bot(text, int, boolean) from public, anon, authenticated;

-- Separate player and host messages by direction. Each private topic is scoped
-- to a single occupied seat, so other seats cannot receive that player's hand.
create or replace function public.can_access_game_topic(p_topic text, p_writing boolean)
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    split_part(p_topic, ':', 1) = 'kout-game' and
    array_length(string_to_array(p_topic, ':'), 1) = 4 and
    exists (
      select 1 from public.rooms room
      cross join lateral jsonb_array_elements(room.seats) as seat
      where room.code = split_part(p_topic, ':', 2) and room.status = 'playing'
        and seat->>'id' = split_part(p_topic, ':', 3)
        and not coalesce((seat->>'bot')::boolean, false)
        and case split_part(p_topic, ':', 4)
          when 'up' then case when p_writing then seat->>'id' = auth.uid()::text else room.host_id = auth.uid() end
          when 'down' then case when p_writing then room.host_id = auth.uid() else seat->>'id' = auth.uid()::text end
          else false
        end
    ), false);
$$;

revoke execute on function public.can_access_game_topic(text, boolean) from public, anon;
grant execute on function public.can_access_game_topic(text, boolean) to authenticated;

drop policy if exists "game players receive authorized broadcasts" on realtime.messages;
create policy "game players receive authorized broadcasts" on realtime.messages
for select to authenticated using (
  extension = 'broadcast' and public.can_access_game_topic(realtime.topic(), false)
);
drop policy if exists "game players send authorized broadcasts" on realtime.messages;
create policy "game players send authorized broadcasts" on realtime.messages
for insert to authenticated with check (
  extension = 'broadcast' and public.can_access_game_topic(realtime.topic(), true)
);

create table if not exists public.room_time_extensions (
  id uuid primary key,
  room_code text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  minutes int not null,
  ends_at timestamptz not null,
  balance_after bigint not null
);
alter table public.room_time_extensions enable row level security;
revoke all on public.room_time_extensions from public, anon, authenticated;

create or replace function public.extend_live_room(
  p_room_code text, p_minutes int, p_request_id uuid
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  previous public.room_time_extensions;
  room public.rooms;
  price int;
  balance bigint;
  deadline timestamptz;
begin
  if uid is null or coalesce((auth.jwt()->>'is_anonymous')::boolean, true) then
    raise exception 'not_authenticated';
  end if;
  if p_request_id is null or p_minutes is null or p_minutes not in (20, 40, 60, 80, 100, 120) then
    raise exception 'invalid_extension';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text, 0));
  select * into previous from public.room_time_extensions where id = p_request_id;
  if found then
    if previous.user_id <> uid or previous.room_code <> upper(p_room_code) or previous.minutes <> p_minutes then
      raise exception 'request_conflict';
    end if;
    return jsonb_build_object('ends_at', previous.ends_at);
  end if;

  select * into room from public.rooms where code = upper(p_room_code) for update;
  if not found or room.status <> 'playing' or coalesce(room.game_ends_at, now()) <= now() then
    raise exception 'room_not_playing';
  end if;
  if not exists (select 1 from jsonb_array_elements(room.seats) as seat where seat->>'id' = uid::text) then
    raise exception 'not_in_room';
  end if;

  price := (p_minutes / 20) * 500;
  update public.profiles set coins = coins - price, updated_at = now()
    where id = uid and coins >= price returning coins into balance;
  if not found then raise exception 'insufficient_coins'; end if;

  deadline := room.game_ends_at + make_interval(mins => p_minutes);
  update public.rooms set game_ends_at = deadline where code = room.code;
  insert into public.coin_transactions(user_id, amount, type, room_code, order_id, balance_after, description)
    values (uid, -price, 'room_extend_time', room.code, 'room-extension:' || p_request_id::text,
      balance, 'تمديد وقت الغرفة');
  insert into public.room_time_extensions(id, room_code, user_id, minutes, ends_at, balance_after)
    values (p_request_id, room.code, uid, p_minutes, deadline, balance);
  return jsonb_build_object('ends_at', deadline);
end $$;

revoke execute on function public.extend_live_room(text, int, uuid) from public, anon;
grant execute on function public.extend_live_room(text, int, uuid) to authenticated;
