-- Doredor: bekleyen tüm veritabanı değişiklikleri tek dosyada.
-- Supabase panelinde SQL Editor'e yapıştırıp bir kez çalıştırın. Mevcut veriye dokunmaz, tekrar çalıştırmak güvenlidir.

-- ===== 20261208_doredor_follows.sql =====
-- Doredor: takip sistemi.
-- Supabase SQL Editor'de bir kez çalıştırın; tekrar çalıştırmak güvenlidir. Mevcut veriye dokunmaz.

-- Takip
create table if not exists public.doredor_follows (
  follower   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  followee   uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower, followee),
  check (follower <> followee)
);
create index if not exists doredor_follows_followee_idx on public.doredor_follows (followee);
alter table public.doredor_follows enable row level security;

drop policy if exists "doredor: takipler herkese acik" on public.doredor_follows;
create policy "doredor: takipler herkese acik" on public.doredor_follows
  for select using (true);

drop policy if exists "doredor: kendi adina takip eder" on public.doredor_follows;
create policy "doredor: kendi adina takip eder" on public.doredor_follows
  for insert to authenticated
  with check (
    follower = (select auth.uid())
    and exists (select 1 from public.doredor_profiles p where p.user_id = (select auth.uid()))
    and exists (select 1 from public.doredor_profiles p where p.user_id = followee)
  );

drop policy if exists "doredor: kendi takibini birakir" on public.doredor_follows;
create policy "doredor: kendi takibini birakir" on public.doredor_follows
  for delete to authenticated using (follower = (select auth.uid()));

grant select on public.doredor_follows to anon, authenticated;
grant insert (followee), delete on public.doredor_follows to authenticated;

-- ===== 20261210_doredor_comment_likes.sql =====
-- Doredor: yorum beğenileri. Yalnızca yeni tablo ekler, mevcut veriye dokunmaz.
-- Supabase SQL Editor'de bir kez çalıştırın; tekrar çalıştırmak güvenlidir.
create table if not exists public.doredor_comment_likes (
  comment_id uuid not null references public.doredor_comments(id) on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
create index if not exists doredor_comment_likes_user_idx on public.doredor_comment_likes (user_id);
alter table public.doredor_comment_likes enable row level security;

drop policy if exists "doredor: yorum begenileri herkese acik" on public.doredor_comment_likes;
create policy "doredor: yorum begenileri herkese acik" on public.doredor_comment_likes
  for select using (true);

drop policy if exists "doredor: kendi adina begenir" on public.doredor_comment_likes;
create policy "doredor: kendi adina begenir" on public.doredor_comment_likes
  for insert to authenticated with check (user_id = (select auth.uid()));

drop policy if exists "doredor: kendi begenisini geri alir" on public.doredor_comment_likes;
create policy "doredor: kendi begenisini geri alir" on public.doredor_comment_likes
  for delete to authenticated using (user_id = (select auth.uid()));

grant select on public.doredor_comment_likes to anon, authenticated;
grant insert (comment_id), delete on public.doredor_comment_likes to authenticated;

-- ===== 20261210_doredor_blocks_reports.sql =====
-- Doredor: engelleme ve şikayet. Yalnızca yeni tablolar ve ek bir kısıtlama ekler, mevcut veriye dokunmaz.
-- Supabase SQL Editor'de bir kez çalıştırın; tekrar çalıştırmak güvenlidir.

-- Engellenen hesaplar
create table if not exists public.doredor_blocks (
  blocker    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  blocked    uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
alter table public.doredor_blocks enable row level security;
drop policy if exists "doredor: kendi engellerini gorur" on public.doredor_blocks;
create policy "doredor: kendi engellerini gorur" on public.doredor_blocks
  for select to authenticated using (blocker = (select auth.uid()));
drop policy if exists "doredor: kendi adina engeller" on public.doredor_blocks;
create policy "doredor: kendi adina engeller" on public.doredor_blocks
  for insert to authenticated with check (blocker = (select auth.uid()));
drop policy if exists "doredor: kendi engelini kaldirir" on public.doredor_blocks;
create policy "doredor: kendi engelini kaldirir" on public.doredor_blocks
  for delete to authenticated using (blocker = (select auth.uid()));
grant select, delete on public.doredor_blocks to authenticated;
grant insert (blocked) on public.doredor_blocks to authenticated;

-- Engellenen kişi, engelleyene özel mesaj gönderemez (mevcut kurallara ek bir kısıtlama).
-- Engel listesi gizli olduğu için kontrol, yalnızca evet/hayır döndüren bir fonksiyonla yapılır.
create or replace function public.doredor_blocked_by(p_blocker uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.doredor_blocks where blocker = p_blocker and blocked = auth.uid());
$$;
revoke execute on function public.doredor_blocked_by(uuid) from public, anon;
grant execute on function public.doredor_blocked_by(uuid) to authenticated;
drop policy if exists "doredor: engelliye mesaj yok" on public.doredor_dms;
create policy "doredor: engelliye mesaj yok" on public.doredor_dms
  as restrictive for insert to authenticated
  with check (not public.doredor_blocked_by(recipient));

-- Şikayetler: üyeler yalnızca gönderebilir; okumak için Supabase panelini kullanın.
create table if not exists public.doredor_reports (
  id          bigint generated always as identity primary key,
  reporter    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  target_type text not null check (target_type in ('profile', 'track', 'comment', 'message')),
  target_id   text not null check (char_length(target_id) <= 64),
  reason      text not null check (char_length(reason) between 1 and 80),
  details     text check (details is null or char_length(details) <= 500),
  created_at  timestamptz not null default now()
);
alter table public.doredor_reports enable row level security;
drop policy if exists "doredor: sikayet gonderir" on public.doredor_reports;
create policy "doredor: sikayet gonderir" on public.doredor_reports
  for insert to authenticated with check (reporter = (select auth.uid()));
grant insert (target_type, target_id, reason, details) on public.doredor_reports to authenticated;

