-- Odalar: mesajlara tepki (beğeni/emoji), oda açıklaması, müdavimler (ziyaret sayısı) ve bağış sıralaması.

-- 1) Mesaj tepkileri
create table if not exists public.doredor_room_reactions (
  message_id bigint not null references public.doredor_room_messages (id) on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  emoji      text not null check (emoji in ('❤️', '👍', '😂', '😮', '😢', '🔥', '👏', '🎵')),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);
create index if not exists doredor_room_reactions_msg on public.doredor_room_reactions (message_id);
alter table public.doredor_room_reactions enable row level security;
drop policy if exists "doredor: tepkiler açık" on public.doredor_room_reactions;
create policy "doredor: tepkiler açık" on public.doredor_room_reactions for select using (true);
drop policy if exists "doredor: üye tepki bırakır" on public.doredor_room_reactions;
create policy "doredor: üye tepki bırakır" on public.doredor_room_reactions for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and (select count(*) from doredor_room_reactions r where r.message_id = doredor_room_reactions.message_id and r.user_id = (select auth.uid())) < 3);
drop policy if exists "doredor: kendi tepkisini kaldırır" on public.doredor_room_reactions;
create policy "doredor: kendi tepkisini kaldırır" on public.doredor_room_reactions for delete to authenticated using (user_id = (select auth.uid()));
grant select on public.doredor_room_reactions to anon, authenticated;
grant insert (message_id, emoji) on public.doredor_room_reactions to authenticated;
grant delete on public.doredor_room_reactions to authenticated;

-- 2) Oda açıklaması
alter table public.doredor_rooms add column if not exists description text not null default '' check (char_length(description) <= 500);
grant insert (description) on public.doredor_rooms to authenticated;
grant update (description) on public.doredor_rooms to authenticated;

-- 3) Müdavimler: kişi başına ziyaret sayısı (6 saatte bir sayılır)
create table if not exists public.doredor_room_visits (
  room_id  uuid not null references public.doredor_rooms (id) on delete cascade,
  user_id  uuid not null references auth.users (id) on delete cascade,
  visits   integer not null default 1,
  first_at timestamptz not null default now(),
  last_at  timestamptz not null default now(),
  primary key (room_id, user_id)
);
create index if not exists doredor_room_visits_top on public.doredor_room_visits (room_id, visits desc);
alter table public.doredor_room_visits enable row level security;
drop policy if exists "doredor: müdavimler açık" on public.doredor_room_visits;
create policy "doredor: müdavimler açık" on public.doredor_room_visits for select using (true);
grant select on public.doredor_room_visits to anon, authenticated;

create or replace function public.doredor_room_visit(p_room uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); n integer;
begin
  if me is null or not exists (select 1 from doredor_profiles where user_id = me) then return 0; end if;
  if not exists (select 1 from doredor_rooms where id = p_room) then return 0; end if;
  insert into doredor_room_visits (room_id, user_id) values (p_room, me)
  on conflict (room_id, user_id) do update
    set visits = doredor_room_visits.visits + case when doredor_room_visits.last_at < now() - interval '6 hours' then 1 else 0 end,
        last_at = now()
  returning visits into n;
  return n;
end $$;
revoke execute on function public.doredor_room_visit(uuid) from public, anon;
grant execute on function public.doredor_room_visit(uuid) to authenticated;

-- 4) Oda istatistikleri: bağış sıralaması, son bağışlar, müdavimler
create or replace function public.doredor_room_stats(p_room uuid)
returns jsonb language sql stable set search_path = public as $$
  select jsonb_build_object(
    'donors', coalesce((select jsonb_agg(d order by d.total desc) from (
        select user_id as u, sum(amount)::int as total, count(*)::int as n
          from doredor_room_messages where room_id = p_room and kind = 'donate'
         group by user_id order by sum(amount) desc limit 20) d), '[]'::jsonb),
    'recent', coalesce((select jsonb_agg(r order by r.id desc) from (
        select id, user_id as u, to_user as t, amount, body, created_at
          from doredor_room_messages where room_id = p_room and kind = 'donate'
         order by id desc limit 20) r), '[]'::jsonb),
    'regulars', coalesce((select jsonb_agg(v order by v.visits desc, v.last_at desc) from (
        select user_id as u, visits, last_at
          from doredor_room_visits where room_id = p_room
         order by visits desc, last_at desc limit 20) v), '[]'::jsonb));
$$;
grant execute on function public.doredor_room_stats(uuid) to anon, authenticated;
revoke truncate, references, trigger on public.doredor_room_reactions, public.doredor_room_visits from anon, authenticated;

-- 5) Oda yetkilileri: oda sahibi moderatör atar ve izinlerini belirler.
--    İzinler: msg_delete (mesaj sil), seat (koltuktan indir / mikrofon kapat), ban (odadan at), edit_info (açıklamayı düzenle)
create table if not exists public.doredor_room_mods (
  room_id    uuid not null references public.doredor_rooms (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  perms      text[] not null default array['msg_delete', 'seat']::text[]
             check (perms <@ array['msg_delete', 'seat', 'ban', 'edit_info']::text[]),
  created_at timestamptz not null default now(),
  primary key (room_id, user_id)
);
alter table public.doredor_room_mods enable row level security;
drop policy if exists "doredor: yetkililer açık" on public.doredor_room_mods;
create policy "doredor: yetkililer açık" on public.doredor_room_mods for select using (true);
drop policy if exists "doredor: sahip yetkili atar" on public.doredor_room_mods;
create policy "doredor: sahip yetkili atar" on public.doredor_room_mods for insert to authenticated
  with check (exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid()))
    and user_id <> (select auth.uid())
    and exists (select 1 from doredor_profiles p where p.user_id = doredor_room_mods.user_id)
    and (select count(*) from doredor_room_mods m where m.room_id = doredor_room_mods.room_id) < 10);
drop policy if exists "doredor: sahip izinleri değiştirir" on public.doredor_room_mods;
create policy "doredor: sahip izinleri değiştirir" on public.doredor_room_mods for update to authenticated
  using (exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid())))
  with check (exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid())));
drop policy if exists "doredor: sahip ya da kendisi bırakır" on public.doredor_room_mods;
create policy "doredor: sahip ya da kendisi bırakır" on public.doredor_room_mods for delete to authenticated
  using (user_id = (select auth.uid()) or exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid())));
grant select on public.doredor_room_mods to anon, authenticated;
grant insert (room_id, user_id, perms) on public.doredor_room_mods to authenticated;
grant update (perms) on public.doredor_room_mods to authenticated;
grant delete on public.doredor_room_mods to authenticated;

create or replace function public.doredor_room_can(p_room uuid, p_perm text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from doredor_rooms where id = p_room and owner = auth.uid())
      or exists (select 1 from doredor_room_mods where room_id = p_room and user_id = auth.uid() and p_perm = any (perms));
$$;
revoke execute on function public.doredor_room_can(uuid, text) from public, anon;
grant execute on function public.doredor_room_can(uuid, text) to authenticated;

-- Odadan atılanlar: yazamaz, tepki bırakamaz; istemci odaya girmesine izin vermez.
create table if not exists public.doredor_room_bans (
  room_id    uuid not null references public.doredor_rooms (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  banned_by  uuid not null default auth.uid() references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (room_id, user_id)
);
alter table public.doredor_room_bans enable row level security;
drop policy if exists "doredor: atılanlar açık" on public.doredor_room_bans;
create policy "doredor: atılanlar açık" on public.doredor_room_bans for select using (true);
drop policy if exists "doredor: yetkili atar" on public.doredor_room_bans;
create policy "doredor: yetkili atar" on public.doredor_room_bans for insert to authenticated
  with check (banned_by = (select auth.uid()) and doredor_room_can(room_id, 'ban')
    and not exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = doredor_room_bans.user_id)
    and (exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid()))
         or not exists (select 1 from doredor_room_mods m where m.room_id = doredor_room_bans.room_id and m.user_id = doredor_room_bans.user_id)));
drop policy if exists "doredor: yetkili affeder" on public.doredor_room_bans;
create policy "doredor: yetkili affeder" on public.doredor_room_bans for delete to authenticated using (doredor_room_can(room_id, 'ban'));
grant select on public.doredor_room_bans to anon, authenticated;
grant insert (room_id, user_id) on public.doredor_room_bans to authenticated;
grant delete on public.doredor_room_bans to authenticated;

-- Atılan kişi odaya yazamaz / tepki bırakamaz; yetkili mesaj silebilir.
drop policy if exists "doredor: üye yazar" on public.doredor_room_messages;
create policy "doredor: üye yazar" on public.doredor_room_messages for insert to authenticated
  with check (user_id = (select auth.uid()) and kind = 'text' and char_length(btrim(body)) between 1 and 500
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_bans b where b.room_id = doredor_room_messages.room_id and b.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m where m.user_id = (select auth.uid()) and m.created_at > now() - interval '700 milliseconds'));
drop policy if exists "doredor: kendi mesajını ya da oda sahibi siler" on public.doredor_room_messages;
create policy "doredor: kendi mesajını ya da oda sahibi siler" on public.doredor_room_messages for delete to authenticated
  using (user_id = (select auth.uid()) or doredor_room_can(room_id, 'msg_delete'));
drop policy if exists "doredor: üye tepki bırakır" on public.doredor_room_reactions;
create policy "doredor: üye tepki bırakır" on public.doredor_room_reactions for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m join doredor_room_bans b on b.room_id = m.room_id
                     where m.id = doredor_room_reactions.message_id and b.user_id = (select auth.uid()))
    and (select count(*) from doredor_room_reactions r where r.message_id = doredor_room_reactions.message_id and r.user_id = (select auth.uid())) < 3);

-- Açıklamayı sahip ya da 'edit_info' izinli yetkili değiştirir.
revoke update (description) on public.doredor_rooms from authenticated;
create or replace function public.doredor_room_set_desc(p_room uuid, p_desc text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not doredor_room_can(p_room, 'edit_info') then raise exception 'Bu odada yetkin yok' using errcode = 'P0001'; end if;
  update doredor_rooms set description = left(btrim(coalesce(p_desc, '')), 500) where id = p_room;
end $$;
revoke execute on function public.doredor_room_set_desc(uuid, text) from public, anon;
grant execute on function public.doredor_room_set_desc(uuid, text) to authenticated;
revoke truncate, references, trigger on public.doredor_room_mods, public.doredor_room_bans from anon, authenticated;
