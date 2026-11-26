drop policy if exists "rooms readable" on public.rooms;
create policy "rooms readable" on public.rooms
for select to authenticated using (
  host_id = (select auth.uid()) or
  seats @> jsonb_build_array(jsonb_build_object('id', (select auth.uid())::text))
);

drop policy if exists "room members can subscribe to room updates" on realtime.messages;
create policy "room members can subscribe to room updates" on realtime.messages
for select to authenticated using (
  extension = 'broadcast' and exists (
    select 1 from public.rooms
    where 'room-db-' || code = realtime.topic()
  )
);
