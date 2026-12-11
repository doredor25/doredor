-- Özel oda paketi süresi bitince oda kendiliğinden herkese açık sayılır
create or replace function public.doredor_room_private_ok(p_owner uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from doredor_subs where user_id = p_owner and plan = 'roomlock' and ends_at > now())
$$;
create or replace function public.doredor_room_access(p_room uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from doredor_rooms r where r.id = p_room and (
      r.access = 'public' or r.owner = auth.uid() or not doredor_room_private_ok(r.owner)
      or exists (select 1 from doredor_room_members m where m.room_id = r.id and m.user_id = auth.uid())
      or exists (select 1 from doredor_room_mods d where d.room_id = r.id and d.user_id = auth.uid())))
$$;
-- Yazma izni: erişim + susturulmamış + yavaş mod
create or replace function public.doredor_room_chat_ok(p_room uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select doredor_room_access(p_room)
    and not exists (select 1 from doredor_room_timeouts t where t.room_id = p_room and t.user_id = auth.uid() and t.until > now())
    and not exists (select 1 from doredor_rooms r join doredor_room_messages m on m.room_id = r.id
         where r.id = p_room and r.slow_mode > 0 and m.user_id = auth.uid() and m.kind = 'text'
           and m.created_at > now() - make_interval(secs => r.slow_mode)
           and r.owner <> auth.uid() and not exists (select 1 from doredor_room_mods d where d.room_id = r.id and d.user_id = auth.uid()))
$$;
alter policy "doredor: üye yazar" on public.doredor_room_messages
  with check ((user_id = (select auth.uid())) and (kind = 'text') and (char_length(btrim(body)) between 1 and 500)
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_bans b where b.room_id = doredor_room_messages.room_id and b.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m where m.user_id = (select auth.uid()) and m.created_at > now() - interval '0.7 seconds')
    and doredor_room_chat_ok(room_id));
alter policy "doredor: oda sohbeti açık" on public.doredor_room_messages using (doredor_room_access(room_id));

-- Oda ayarları (sadece sahibi). Davetli/şifreli oda için Özel oda paketi gerekir.
create or replace function public.doredor_room_settings(p_room uuid, p_access text, p_speak text, p_slow integer, p_code text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r doredor_rooms;
begin
  select * into r from doredor_rooms where id = p_room;
  if not found or r.owner <> auth.uid() then raise exception 'Sadece oda sahibi değiştirebilir' using errcode = 'P0001'; end if;
  if p_access not in ('public','invite','locked') or p_speak not in ('all','approved','request') or p_slow not between 0 and 120 then
    raise exception 'Geçersiz ayar' using errcode = 'P0001'; end if;
  if p_access <> 'public' and not doredor_room_private_ok(r.owner) then
    raise exception 'Özel oda paketi gerekli' using errcode = 'P0001'; end if;
  if p_access = 'locked' then
    if p_code is not null and btrim(p_code) <> '' then
      if char_length(btrim(p_code)) not between 4 and 12 then raise exception 'Şifre 4-12 karakter olmalı' using errcode = 'P0001'; end if;
      insert into doredor_room_secrets (room_id, code_hash) values (p_room, extensions.crypt(btrim(p_code), extensions.gen_salt('bf')))
        on conflict (room_id) do update set code_hash = excluded.code_hash;
    elsif not exists (select 1 from doredor_room_secrets where room_id = p_room) then
      raise exception 'Şifreli oda için şifre belirle' using errcode = 'P0001';
    end if;
  end if;
  update doredor_rooms set access = p_access, speak = p_speak, slow_mode = p_slow where id = p_room;
end $$;
revoke execute on function public.doredor_room_settings(uuid, text, text, integer, text) from public, anon;
grant execute on function public.doredor_room_settings(uuid, text, text, integer, text) to authenticated;

-- Şifreli odaya giriş: doğru şifre üyeliği açar
create or replace function public.doredor_room_join(p_room uuid, p_code text) returns boolean
language plpgsql security definer set search_path = public as $$
declare h text;
begin
  if auth.uid() is null then raise exception 'Giriş gerekli'; end if;
  if exists (select 1 from doredor_room_bans where room_id = p_room and user_id = auth.uid()) then return false; end if;
  select code_hash into h from doredor_room_secrets where room_id = p_room;
  if h is null or extensions.crypt(btrim(coalesce(p_code,'')), h) <> h then
    perform pg_sleep(0.6); return false; end if;
  insert into doredor_room_members (room_id, user_id, added_by) values (p_room, auth.uid(), auth.uid()) on conflict do nothing;
  return true;
end $$;
revoke execute on function public.doredor_room_join(uuid, text) from public, anon;
grant execute on function public.doredor_room_join(uuid, text) to authenticated;

-- Jetonla Özel oda paketi
create or replace function public.doredor_coin_price(p_item text) returns integer language sql immutable as $$
  select case p_item when 'premium' then 400 when 'room6' then 300 when 'room10' then 500 when 'roomlock' then 1300
    when 'boost_day' then 200 when 'boost_week' then 1100 when 'boost_month' then 3000 end
$$;

alter table public.doredor_subs drop constraint doredor_subs_plan_check;
alter table public.doredor_subs add constraint doredor_subs_plan_check check (plan in ('premium','room6','room10','roomlock'));
