-- Oda mesajlarında kullanıcı başına tek tepki: başka emojiye geçmek eskisini değiştirir.
alter policy "doredor: üye tepki bırakır" on public.doredor_room_reactions
  with check (user_id = (select auth.uid())
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m join doredor_room_bans b on b.room_id = m.room_id
                     where m.id = doredor_room_reactions.message_id and b.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_reactions r where r.message_id = doredor_room_reactions.message_id and r.user_id = (select auth.uid())));

-- Eski kuraldan kalan fazla tepkileri temizle (her kullanıcının en yenisi kalır) ve tekliği zorunlu kıl.
delete from public.doredor_room_reactions r using public.doredor_room_reactions n
 where r.message_id = n.message_id and r.user_id = n.user_id and (r.created_at, r.emoji) < (n.created_at, n.emoji);
create unique index if not exists doredor_room_reactions_one on public.doredor_room_reactions (message_id, user_id);
