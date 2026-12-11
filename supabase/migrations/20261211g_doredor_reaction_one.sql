-- Oda mesajlarında kullanıcı başına tek tepki: başka emojiye geçmek eskisini değiştirir.
alter policy "doredor: üye tepki bırakır" on public.doredor_room_reactions
  with check (user_id = (select auth.uid())
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m join doredor_room_bans b on b.room_id = m.room_id
                     where m.id = doredor_room_reactions.message_id and b.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_reactions r where r.message_id = doredor_room_reactions.message_id and r.user_id = (select auth.uid())));
