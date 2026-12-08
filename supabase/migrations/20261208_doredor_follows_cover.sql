-- Doredor: takip sistemi ve profil kapak fotoğrafı.
-- Supabase SQL Editor'de bir kez çalıştırın; tekrar çalıştırmak güvenlidir. Mevcut veriye dokunmaz.

-- Profil kapak fotoğrafı
alter table public.doredor_profiles add column if not exists cover_url text
  check (cover_url is null or char_length(cover_url) <= 500);
grant select (cover_url) on public.doredor_profiles to anon, authenticated;
grant update (cover_url) on public.doredor_profiles to authenticated;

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
