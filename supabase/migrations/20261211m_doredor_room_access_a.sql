-- Oda erişimi (herkese açık / davetli / şifreli), konuşma izni, yavaş mod, süreli susturma
alter table public.doredor_rooms
  add column if not exists access text not null default 'public' check (access in ('public','invite','locked')),
  add column if not exists speak text not null default 'all' check (speak in ('all','approved','request')),
  add column if not exists slow_mode integer not null default 0 check (slow_mode between 0 and 120);

-- Şifre herkese açık oda tablosunda durmaz
create table if not exists public.doredor_room_secrets (
  room_id uuid primary key references public.doredor_rooms(id) on delete cascade,
  code_hash text not null);
alter table public.doredor_room_secrets enable row level security;
revoke all on public.doredor_room_secrets from anon, authenticated;

-- Davetliler / şifreyi bilip girenler
create table if not exists public.doredor_room_members (
  room_id uuid references public.doredor_rooms(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  added_by uuid, created_at timestamptz not null default now(),
  primary key (room_id, user_id));
alter table public.doredor_room_members enable row level security;
create policy "doredor: davetli kendini ve yetkili herkesi görür" on public.doredor_room_members for select
  using (user_id = (select auth.uid()) or doredor_room_can(room_id, 'invite'));
create policy "doredor: yetkili davet eder" on public.doredor_room_members for insert
  with check (added_by = (select auth.uid()) and doredor_room_can(room_id, 'invite'));
create policy "doredor: yetkili ya da kendisi çıkar" on public.doredor_room_members for delete
  using (user_id = (select auth.uid()) or doredor_room_can(room_id, 'invite'));
grant select, insert, delete on public.doredor_room_members to authenticated;

-- Konuşma izni verilenler
create table if not exists public.doredor_room_speakers (
  room_id uuid references public.doredor_rooms(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  granted_by uuid, created_at timestamptz not null default now(),
  primary key (room_id, user_id));
alter table public.doredor_room_speakers enable row level security;
create policy "doredor: konuşmacılar açık" on public.doredor_room_speakers for select using (true);
create policy "doredor: yetkili söz verir" on public.doredor_room_speakers for insert
  with check (granted_by = (select auth.uid()) and doredor_room_can(room_id, 'speak'));
create policy "doredor: yetkili söz alır" on public.doredor_room_speakers for delete
  using (user_id = (select auth.uid()) or doredor_room_can(room_id, 'speak'));
grant select, insert, delete on public.doredor_room_speakers to authenticated;
grant select on public.doredor_room_speakers to anon;

-- Süreli susturma (timeout): süre bitene kadar yazamaz, koltuğa geçemez
create table if not exists public.doredor_room_timeouts (
  room_id uuid references public.doredor_rooms(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  until timestamptz not null, by_user uuid, created_at timestamptz not null default now(),
  primary key (room_id, user_id));
alter table public.doredor_room_timeouts enable row level security;
create policy "doredor: susturmalar açık" on public.doredor_room_timeouts for select using (true);
create policy "doredor: yetkili susturur" on public.doredor_room_timeouts for insert
  with check (by_user = (select auth.uid()) and doredor_room_can(room_id, 'timeout')
    and until <= now() + interval '7 days'
    and not exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = user_id)
    and (exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid()))
         or not exists (select 1 from doredor_room_mods m where m.room_id = doredor_room_timeouts.room_id and m.user_id = doredor_room_timeouts.user_id)));
create policy "doredor: yetkili susturmayı kaldırır" on public.doredor_room_timeouts for delete
  using (doredor_room_can(room_id, 'timeout'));
grant select, insert, delete on public.doredor_room_timeouts to authenticated;
grant select on public.doredor_room_timeouts to anon;

-- Özel oda paketi: 30 gün, 649 TL (jetonla 1.300)
insert into public.doredor_catalog (id, kind, label, price_try, coins, days, credits, sort)
  values ('roomlock', 'sub', 'Özel oda', 649, 0, 30, 0, 13) on conflict (id) do nothing;
