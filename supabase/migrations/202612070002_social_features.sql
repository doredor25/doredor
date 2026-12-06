-- Doredor social, messaging, feedback, posts, Reels and Boost foundation
-- Apply after the existing profiles and songs tables have been created.

alter table public.songs
  add column if not exists video_url text,
  add column if not exists chorus_start integer not null default 0,
  add column if not exists chorus_end integer,
  add column if not exists likes_count integer not null default 0;

create table if not exists public.follows (
  follower_id uuid not null references auth.users(id) on delete cascade,
  following_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);
alter table public.follows enable row level security;
drop policy if exists "follows_public_read" on public.follows;
create policy "follows_public_read" on public.follows for select using (true);
drop policy if exists "follows_insert_self" on public.follows;
create policy "follows_insert_self" on public.follows for insert to authenticated with check (follower_id = auth.uid());
drop policy if exists "follows_delete_self" on public.follows;
create policy "follows_delete_self" on public.follows for delete to authenticated using (follower_id = auth.uid());

alter table public.profiles
  add column if not exists followers integer not null default 0;

create or replace function public.doredor_sync_follower_count()
returns trigger language plpgsql security definer set search_path = public
as $
declare target_user uuid;
begin
  if tg_op = 'DELETE' then target_user := old.following_id;
  else target_user := new.following_id;
  end if;
  update public.profiles
     set followers = (select count(*) from public.follows f where f.following_id = target_user)
   where id = target_user;
  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$;
drop trigger if exists doredor_followers_count on public.follows;
create trigger doredor_followers_count
after insert or delete on public.follows
for each row execute function public.doredor_sync_follower_count();

create table if not exists public.song_feedback (
  user_id uuid not null references auth.users(id) on delete cascade,
  song_id text not null,
  reaction text not null check (reaction in ('like','dislike')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, song_id)
);
alter table public.song_feedback enable row level security;
drop policy if exists "song_feedback_read" on public.song_feedback;
create policy "song_feedback_read" on public.song_feedback for select to authenticated using (true);
drop policy if exists "song_feedback_insert_self" on public.song_feedback;
create policy "song_feedback_insert_self" on public.song_feedback for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "song_feedback_update_self" on public.song_feedback;
create policy "song_feedback_update_self" on public.song_feedback for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "song_feedback_delete_self" on public.song_feedback;
create policy "song_feedback_delete_self" on public.song_feedback for delete to authenticated using (user_id = auth.uid());

create or replace function public.doredor_sync_song_likes()
returns trigger language plpgsql security definer set search_path = public
as $$
declare target_song_id text;
begin
  if tg_op = 'DELETE' then target_song_id := old.song_id;
  else target_song_id := new.song_id;
  end if;
  update public.songs
     set likes_count = (select count(*) from public.song_feedback f where f.song_id = target_song_id and f.reaction = 'like')
   where id::text = target_song_id;
  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$$;
drop trigger if exists doredor_song_feedback_count on public.song_feedback;
create trigger doredor_song_feedback_count
after insert or update or delete on public.song_feedback
for each row execute function public.doredor_sync_song_likes();

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid references auth.users(id) on delete cascade,
  room text not null check (room in ('direct','global')),
  body text not null check (char_length(body) between 1 and 1000),
  status text not null default 'pending' check (status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  check ((room = 'global' and recipient_id is null and status = 'accepted')
      or (room = 'direct' and recipient_id is not null))
);
create index if not exists messages_global_created_idx on public.messages(room, created_at desc);
create index if not exists messages_direct_pair_idx on public.messages(sender_id, recipient_id, created_at);
create index if not exists messages_recipient_status_idx on public.messages(recipient_id, status, created_at desc);
alter table public.messages enable row level security;
drop policy if exists "messages_read_participants_or_global" on public.messages;
create policy "messages_read_participants_or_global" on public.messages for select to authenticated
using (room = 'global' or sender_id = auth.uid() or recipient_id = auth.uid());
create or replace function public.doredor_has_accepted_conversation(a uuid, b uuid)
returns boolean language sql stable security definer
set search_path = public
set row_security = off
as $
  select exists (
    select 1 from public.messages m
     where m.room = 'direct' and m.status = 'accepted'
       and ((m.sender_id = a and m.recipient_id = b)
         or (m.sender_id = b and m.recipient_id = a))
  );
$;
grant execute on function public.doredor_has_accepted_conversation(uuid,uuid) to authenticated;

drop policy if exists "messages_insert_own" on public.messages;
create policy "messages_insert_own" on public.messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and (
    (room = 'global' and recipient_id is null and status = 'accepted')
    or
    (room = 'direct' and recipient_id is not null and (
      status = 'pending'
      or (status = 'accepted' and (
        exists (select 1 from public.follows f
                 where f.follower_id = recipient_id and f.following_id = sender_id)
        or public.doredor_has_accepted_conversation(sender_id, recipient_id)
      ))
    ))
  )
);
drop policy if exists "messages_recipient_accept_request" on public.messages;
create policy "messages_recipient_accept_request" on public.messages for update to authenticated
using (room = 'direct' and recipient_id = auth.uid() and status = 'pending')
with check (room = 'direct' and recipient_id = auth.uid() and status = 'accepted');

create table if not exists public.profile_posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(content) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists profile_posts_user_created_idx on public.profile_posts(user_id, created_at desc);
alter table public.profile_posts enable row level security;
drop policy if exists "profile_posts_public_read" on public.profile_posts;
create policy "profile_posts_public_read" on public.profile_posts for select using (true);
drop policy if exists "profile_posts_insert_self" on public.profile_posts;
create policy "profile_posts_insert_self" on public.profile_posts for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "profile_posts_delete_self" on public.profile_posts;
create policy "profile_posts_delete_self" on public.profile_posts for delete to authenticated using (user_id = auth.uid());

create table if not exists public.boost_campaigns (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  target_type text not null check (target_type in ('song','profile')),
  target_id text not null,
  plan text not null check (plan in ('daily','weekly','monthly')),
  price_try integer not null check (price_try in (100,550,1500)),
  status text not null default 'pending_payment' check (status in ('pending_payment','active','expired','cancelled')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.boost_campaigns enable row level security;
drop policy if exists "boost_campaigns_read_own" on public.boost_campaigns;
create policy "boost_campaigns_read_active_or_own" on public.boost_campaigns for select to authenticated using (status = 'active' or user_id = auth.uid());
drop policy if exists "boost_campaigns_create_own_pending" on public.boost_campaigns;
create policy "boost_campaigns_create_own_pending" on public.boost_campaigns for insert to authenticated
with check (user_id = auth.uid() and status = 'pending_payment');

-- Public profile lookup is needed to display usernames in the community.
alter table public.profiles enable row level security;
drop policy if exists "profiles_public_read" on public.profiles;
create policy "profiles_public_read" on public.profiles for select using (true);

-- Optional user-uploaded Reels clips. The bucket is public for playback;
-- writes are restricted to the authenticated user's own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('reel-videos','reel-videos',true,52428800,array['video/mp4','video/webm','video/quicktime'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
drop policy if exists "reel_videos_public_read" on storage.objects;
create policy "reel_videos_public_read" on storage.objects for select using (bucket_id = 'reel-videos');
drop policy if exists "reel_videos_insert_own" on storage.objects;
create policy "reel_videos_insert_own" on storage.objects for insert to authenticated
with check (bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "reel_videos_update_own" on storage.objects;
create policy "reel_videos_update_own" on storage.objects for update to authenticated
using (bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "reel_videos_delete_own" on storage.objects;
create policy "reel_videos_delete_own" on storage.objects for delete to authenticated
using (bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages') then
    execute 'alter publication supabase_realtime add table public.messages';
  end if;
end $$;

-- Explicit grants; row-level security remains the enforcement boundary.
grant select on public.profiles, public.follows, public.song_feedback, public.profile_posts to anon, authenticated;
grant select, insert, update, delete on public.follows, public.song_feedback, public.messages, public.profile_posts, public.boost_campaigns to authenticated;
