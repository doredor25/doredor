-- Doredor güvenlik sertleştirmesi
-- Tekrar çalıştırılabilir; önceki migration dosyaları değiştirilmez.

-- Şarkı satırlarını yalnızca sahibi güncelleyebilir. Önceki geniş UPDATE
-- politikaları varsa kaldırılır; dinlenme sayısı RPC üzerinden artırılır.
alter table public.songs enable row level security;
do $$
declare p record;
begin
  for p in
    select policyname from pg_policies
    where schemaname='public' and tablename='songs' and cmd='UPDATE'
  loop
    execute format('drop policy %I on public.songs', p.policyname);
  end loop;
end
$$;
create policy songs_update_owner
  on public.songs for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
revoke update on public.songs from public, anon;
grant update on public.songs to authenticated;

create or replace function public.increment_plays(song_id uuid)
returns void
language plpgsql
security definer
set search_path = public
set row_security = off
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.songs
     set plays = coalesce(plays, 0) + 1
   where id::text = song_id::text;
end;
$$;
revoke all on function public.increment_plays(uuid) from public, anon;
grant execute on function public.increment_plays(uuid) to authenticated;

-- Profiller: herkes okuyabilir, yazma ve silme yalnızca satır sahibine ait.
alter table public.profiles enable row level security;
drop policy if exists profiles_public_read on public.profiles;
create policy profiles_public_read on public.profiles
  for select using (true);
drop policy if exists profiles_insert_self on public.profiles;
create policy profiles_insert_self on public.profiles
  for insert to authenticated with check (id = auth.uid());
drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
drop policy if exists profiles_delete_self on public.profiles;
create policy profiles_delete_self on public.profiles
  for delete to authenticated using (id = auth.uid());

-- Takip ilişkileri: takip eden kullanıcı kendi ilişkisini yönetebilir.
alter table public.follows enable row level security;
drop policy if exists follows_public_read on public.follows;
drop policy if exists follows_insert_self on public.follows;
drop policy if exists follows_delete_self on public.follows;
create policy follows_public_read on public.follows for select using (true);
create policy follows_insert_self on public.follows
  for insert to authenticated with check (follower_id = auth.uid());
create policy follows_delete_self on public.follows
  for delete to authenticated using (follower_id = auth.uid());

-- Beğeni/tepki satırları yalnızca kullanıcıya aittir.
alter table public.song_feedback enable row level security;
drop policy if exists song_feedback_read on public.song_feedback;
drop policy if exists song_feedback_insert_self on public.song_feedback;
drop policy if exists song_feedback_update_self on public.song_feedback;
drop policy if exists song_feedback_delete_self on public.song_feedback;
create policy song_feedback_read on public.song_feedback
  for select to authenticated using (true);
create policy song_feedback_insert_self on public.song_feedback
  for insert to authenticated with check (user_id = auth.uid());
create policy song_feedback_update_self on public.song_feedback
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy song_feedback_delete_self on public.song_feedback
  for delete to authenticated using (user_id = auth.uid());

-- Beğeni sayısını kaynak tabloya göre sunucuda eşitle.
create or replace function public.doredor_sync_song_likes()
returns trigger
language plpgsql
security definer
set search_path = public
set row_security = off
as $$
declare
  old_song_id text;
  new_song_id text;
begin
  if tg_op <> 'INSERT' then old_song_id := old.song_id; end if;
  if tg_op <> 'DELETE' then new_song_id := new.song_id; end if;

  if old_song_id is not null then
    update public.songs
       set likes_count = (select count(*) from public.song_feedback f
                          where f.song_id = old_song_id and f.reaction = 'like')
     where id::text = old_song_id;
  end if;
  if new_song_id is not null and new_song_id is distinct from old_song_id then
    update public.songs
       set likes_count = (select count(*) from public.song_feedback f
                          where f.song_id = new_song_id and f.reaction = 'like')
     where id::text = new_song_id;
  end if;
  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$$;
drop trigger if exists doredor_song_feedback_count on public.song_feedback;
create trigger doredor_song_feedback_count
  after insert or update or delete on public.song_feedback
  for each row execute function public.doredor_sync_song_likes();

-- Profil gönderileri: okuma herkese açık; bütün yazma işlemleri sahibine ait.
alter table public.profile_posts enable row level security;
drop policy if exists profile_posts_public_read on public.profile_posts;
drop policy if exists profile_posts_insert_self on public.profile_posts;
drop policy if exists profile_posts_update_self on public.profile_posts;
drop policy if exists profile_posts_delete_self on public.profile_posts;
create policy profile_posts_public_read on public.profile_posts for select using (true);
create policy profile_posts_insert_self on public.profile_posts
  for insert to authenticated with check (user_id = auth.uid());
create policy profile_posts_update_self on public.profile_posts
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy profile_posts_delete_self on public.profile_posts
  for delete to authenticated using (user_id = auth.uid());

-- Boost kampanyaları istemci tarafından aktif edilemez; kullanıcı yalnızca
-- kendi bekleyen kampanyasını düzenleyebilir veya silebilir.
alter table public.boost_campaigns enable row level security;
drop policy if exists boost_campaigns_read_active_or_own on public.boost_campaigns;
drop policy if exists boost_campaigns_create_own_pending on public.boost_campaigns;
drop policy if exists boost_campaigns_update_own_pending on public.boost_campaigns;
drop policy if exists boost_campaigns_delete_own_pending on public.boost_campaigns;
create policy boost_campaigns_read_active_or_own on public.boost_campaigns
  for select to authenticated using (status = 'active' or user_id = auth.uid());
create policy boost_campaigns_create_own_pending on public.boost_campaigns
  for insert to authenticated with check (user_id = auth.uid() and status = 'pending_payment');
create policy boost_campaigns_update_own_pending on public.boost_campaigns
  for update to authenticated using (user_id = auth.uid() and status = 'pending_payment')
  with check (user_id = auth.uid() and status = 'pending_payment');
create policy boost_campaigns_delete_own_pending on public.boost_campaigns
  for delete to authenticated using (user_id = auth.uid() and status = 'pending_payment');

-- Mesajların durumunu yalnızca sunucu belirler.
create or replace function public.doredor_enforce_message_rules()
returns trigger
language plpgsql
security definer
set search_path = public
set row_security = off
as $$
declare
  sent_last_minute integer;
begin
  if tg_op = 'INSERT' then
    if auth.uid() is null or new.sender_id <> auth.uid() then
      raise exception 'Invalid message sender';
    end if;
    if new.body is null or char_length(btrim(new.body)) < 1 then
      raise exception 'Message body cannot be empty';
    end if;

    if new.room = 'direct' then
      if new.recipient_id is null or new.recipient_id = new.sender_id then
        raise exception 'Invalid direct-message recipient';
      end if;
      if exists (
        select 1 from public.follows f
         where f.follower_id = new.recipient_id
           and f.following_id = new.sender_id
      ) or exists (
        select 1 from public.messages m
         where m.room = 'direct' and m.status = 'accepted'
           and ((m.sender_id = new.sender_id and m.recipient_id = new.recipient_id)
             or (m.sender_id = new.recipient_id and m.recipient_id = new.sender_id))
      ) then
        new.status := 'accepted';
      else
        new.status := 'pending';
      end if;
    elsif new.room = 'global' then
      if char_length(new.body) > 300 then
        raise exception 'Global messages are limited to 300 characters';
      end if;
      new.recipient_id := null;
      new.status := 'accepted';

      perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text, 0));
      select count(*) into sent_last_minute
        from public.messages m
       where m.room = 'global'
         and m.sender_id = auth.uid()
         and m.created_at >= now() - interval '1 minute';
      if sent_last_minute >= 10 then
        raise exception 'Global message rate limit exceeded (10 per minute)';
      end if;
    else
      raise exception 'Invalid message room';
    end if;
    return new;
  end if;

  -- Alıcı yalnızca pending -> accepted geçişini yapabilir; mesajın diğer
  -- alanları bu işlem sırasında değiştirilemez.
  if auth.uid() is null
     or old.room <> 'direct'
     or old.recipient_id <> auth.uid()
     or old.status <> 'pending'
     or new.status <> 'accepted'
     or new.id is distinct from old.id
     or new.sender_id is distinct from old.sender_id
     or new.recipient_id is distinct from old.recipient_id
     or new.room is distinct from old.room
     or new.body is distinct from old.body
     or new.created_at is distinct from old.created_at then
    raise exception 'Only the recipient can accept a pending message request';
  end if;
  return new;
end;
$$;
drop trigger if exists doredor_message_rules on public.messages;
create trigger doredor_message_rules
  before insert or update on public.messages
  for each row execute function public.doredor_enforce_message_rules();

alter table public.messages enable row level security;
drop policy if exists messages_read_participants_or_global on public.messages;
drop policy if exists messages_insert_own on public.messages;
drop policy if exists messages_recipient_accept_request on public.messages;
create policy messages_read_participants_or_global on public.messages
  for select to authenticated
  using (room = 'global' or sender_id = auth.uid() or recipient_id = auth.uid());
create policy messages_insert_own on public.messages
  for insert to authenticated
  with check (sender_id = auth.uid()
    and char_length(body) between 1 and case when room = 'global' then 300 else 1000 end
    and ((room = 'global' and recipient_id is null)
      or (room = 'direct' and recipient_id is not null)));
create policy messages_recipient_accept_request on public.messages
  for update to authenticated
  using (room = 'direct' and recipient_id = auth.uid() and status = 'pending')
  with check (room = 'direct' and recipient_id = auth.uid() and status = 'accepted');

-- Public playback için bucket'lar public; yükleme, değiştirme ve silme
-- yalnızca kullanıcının kendi UUID klasöründe yapılabilir.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('music','music',true,26214400,array['audio/mpeg','audio/mp4','audio/aac','audio/wav','audio/x-wav','audio/ogg','audio/webm','audio/flac','audio/x-flac']),
  ('covers','covers',true,5242880,array['image/jpeg','image/png','image/webp','image/gif']),
  ('reel-videos','reel-videos',true,52428800,array['video/mp4','video/webm','video/quicktime'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists doredor_music_public_read on storage.objects;
drop policy if exists doredor_music_insert_own on storage.objects;
drop policy if exists doredor_music_update_own on storage.objects;
drop policy if exists doredor_music_delete_own on storage.objects;
create policy doredor_music_public_read on storage.objects
  for select using (bucket_id = 'music');
create policy doredor_music_insert_own on storage.objects
  for insert to authenticated with check (
    bucket_id = 'music'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 26214400
    and metadata->>'mimetype' = any(array['audio/mpeg','audio/mp4','audio/aac','audio/wav','audio/x-wav','audio/ogg','audio/webm','audio/flac','audio/x-flac'])
  );
create policy doredor_music_update_own on storage.objects
  for update to authenticated using (
    bucket_id = 'music' and (storage.foldername(name))[1] = auth.uid()::text
  ) with check (
    bucket_id = 'music'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 26214400
    and metadata->>'mimetype' = any(array['audio/mpeg','audio/mp4','audio/aac','audio/wav','audio/x-wav','audio/ogg','audio/webm','audio/flac','audio/x-flac'])
  );
create policy doredor_music_delete_own on storage.objects
  for delete to authenticated using (bucket_id = 'music' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists doredor_covers_public_read on storage.objects;
drop policy if exists doredor_covers_insert_own on storage.objects;
drop policy if exists doredor_covers_update_own on storage.objects;
drop policy if exists doredor_covers_delete_own on storage.objects;
create policy doredor_covers_public_read on storage.objects
  for select using (bucket_id = 'covers');
create policy doredor_covers_insert_own on storage.objects
  for insert to authenticated with check (
    bucket_id = 'covers'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 5242880
    and metadata->>'mimetype' = any(array['image/jpeg','image/png','image/webp','image/gif'])
  );
create policy doredor_covers_update_own on storage.objects
  for update to authenticated using (
    bucket_id = 'covers' and (storage.foldername(name))[1] = auth.uid()::text
  ) with check (
    bucket_id = 'covers'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 5242880
    and metadata->>'mimetype' = any(array['image/jpeg','image/png','image/webp','image/gif'])
  );
create policy doredor_covers_delete_own on storage.objects
  for delete to authenticated using (bucket_id = 'covers' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists doredor_reel_videos_public_read on storage.objects;
drop policy if exists doredor_reel_videos_insert_own on storage.objects;
drop policy if exists doredor_reel_videos_update_own on storage.objects;
drop policy if exists doredor_reel_videos_delete_own on storage.objects;
create policy doredor_reel_videos_public_read on storage.objects
  for select using (bucket_id = 'reel-videos');
create policy doredor_reel_videos_insert_own on storage.objects
  for insert to authenticated with check (
    bucket_id = 'reel-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 52428800
    and metadata->>'mimetype' = any(array['video/mp4','video/webm','video/quicktime'])
  );
create policy doredor_reel_videos_update_own on storage.objects
  for update to authenticated using (
    bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text
  ) with check (
    bucket_id = 'reel-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((metadata->>'size')::bigint, 0) between 1 and 52428800
    and metadata->>'mimetype' = any(array['video/mp4','video/webm','video/quicktime'])
  );
create policy doredor_reel_videos_delete_own on storage.objects
  for delete to authenticated using (bucket_id = 'reel-videos' and (storage.foldername(name))[1] = auth.uid()::text);
