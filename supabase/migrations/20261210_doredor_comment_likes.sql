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
