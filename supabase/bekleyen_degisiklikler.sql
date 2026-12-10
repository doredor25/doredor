-- Doredor: bekleyen veritabanı değişiklikleri (bildirimler ve şarkı sözleri).
-- Supabase panelinde SQL Editor'e yapıştırıp bir kez çalıştırın. Mevcut veriye dokunmaz, tekrar çalıştırmak güvenlidir.
-- (Takip, yorum beğenisi, engelleme ve şikayet tabloları 10 Aralık'ta uygulandı.)

-- ===== 20261210_doredor_notifications.sql =====
-- Doredor: bildirimler (yorum yanıtı, şarkına yorum, yorum beğenisi, mesaj, takip) ve telefon kaydı.
-- Yalnızca yeni tablolar, fonksiyonlar ve tetikleyiciler ekler; mevcut veriye dokunmaz. Tekrar çalıştırmak güvenlidir.

-- Bildirimler: her üye yalnızca kendi bildirimlerini görür, okundu işaretler ve silebilir.
create table if not exists public.doredor_notifications (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  actor      uuid references auth.users(id) on delete cascade,
  type       text not null check (type in ('reply', 'comment', 'comment_like', 'dm', 'follow')),
  track_id   uuid references public.doredor_tracks(id) on delete cascade,
  comment_id uuid references public.doredor_comments(id) on delete cascade,
  body       text check (body is null or char_length(body) <= 140),
  created_at timestamptz not null default now(),
  read_at    timestamptz
);
create index if not exists doredor_notifications_user_idx on public.doredor_notifications (user_id, id desc);
alter table public.doredor_notifications enable row level security;
drop policy if exists "doredor: kendi bildirimlerini gorur" on public.doredor_notifications;
create policy "doredor: kendi bildirimlerini gorur" on public.doredor_notifications
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "doredor: kendi bildirimini okundu yapar" on public.doredor_notifications;
create policy "doredor: kendi bildirimini okundu yapar" on public.doredor_notifications
  for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists "doredor: kendi bildirimini siler" on public.doredor_notifications;
create policy "doredor: kendi bildirimini siler" on public.doredor_notifications
  for delete to authenticated using (user_id = (select auth.uid()));
revoke all on public.doredor_notifications from anon, authenticated;
grant select, delete on public.doredor_notifications to authenticated;
grant update (read_at) on public.doredor_notifications to authenticated;

-- Bildirim oluşturucu (yalnızca tetikleyiciler kullanır). Kendine bildirim yok; alıcı göndereni engellediyse yok.
create or replace function public.doredor_notify(p_user uuid, p_actor uuid, p_type text, p_track uuid, p_comment uuid, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or p_user = p_actor then return; end if;
  if exists (select 1 from doredor_blocks where blocker = p_user and blocked = p_actor) then return; end if;
  -- Aynı kişi aynı yorumu beğenip geri alıp tekrar beğenirse bir saat içinde ikinci kez bildirme.
  if p_type = 'comment_like' and exists (
    select 1 from doredor_notifications
    where user_id = p_user and actor = p_actor and type = 'comment_like' and comment_id = p_comment
      and created_at > now() - interval '1 hour') then return; end if;
  if p_type = 'follow' and exists (
    select 1 from doredor_notifications
    where user_id = p_user and actor = p_actor and type = 'follow' and created_at > now() - interval '1 day') then return; end if;
  insert into doredor_notifications (user_id, actor, type, track_id, comment_id, body)
  values (p_user, p_actor, p_type, p_track, p_comment, left(p_body, 140));
end $$;
revoke execute on function public.doredor_notify(uuid, uuid, text, uuid, uuid, text) from public, anon, authenticated;

-- Yorum: yanıtlanan yorumun sahibine, @etiketlenen kişiye ve şarkının sahibine.
create or replace function public.doredor_on_comment() returns trigger
language plpgsql security definer set search_path = public as $$
declare parent_author uuid; mentioned uuid; owner uuid; tag text;
begin
  begin
    if new.parent_id is not null then
      select user_id into parent_author from doredor_comments where id = new.parent_id;
      perform doredor_notify(parent_author, new.user_id, 'reply', new.track_id, new.id, new.body);
    end if;
    tag := substring(new.body from '^@([A-Za-z0-9_]{3,20})');
    if tag is not null then
      select user_id into mentioned from doredor_profiles where username_lc = lower(tag);
      if mentioned is distinct from parent_author then
        perform doredor_notify(mentioned, new.user_id, 'reply', new.track_id, new.id, new.body);
      end if;
    end if;
    select user_id into owner from doredor_tracks where id = new.track_id;
    if owner is distinct from parent_author and owner is distinct from mentioned then
      perform doredor_notify(owner, new.user_id, 'comment', new.track_id, new.id, new.body);
    end if;
  exception when others then
    raise warning 'doredor bildirim (yorum) atlandı: %', sqlerrm;
  end;
  return new;
end $$;
drop trigger if exists doredor_notify_comment on public.doredor_comments;
create trigger doredor_notify_comment after insert on public.doredor_comments
  for each row execute function public.doredor_on_comment();

-- Yorum beğenisi: yorumun sahibine.
create or replace function public.doredor_on_comment_like() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  begin
    select user_id, track_id, body into c from doredor_comments where id = new.comment_id;
    perform doredor_notify(c.user_id, new.user_id, 'comment_like', c.track_id, new.comment_id, c.body);
  exception when others then
    raise warning 'doredor bildirim (beğeni) atlandı: %', sqlerrm;
  end;
  return new;
end $$;
drop trigger if exists doredor_notify_comment_like on public.doredor_comment_likes;
create trigger doredor_notify_comment_like after insert on public.doredor_comment_likes
  for each row execute function public.doredor_on_comment_like();

-- Özel mesaj: alıcıya.
create or replace function public.doredor_on_dm() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform doredor_notify(new.recipient, new.sender, 'dm', null, null, new.body);
  exception when others then
    raise warning 'doredor bildirim (mesaj) atlandı: %', sqlerrm;
  end;
  return new;
end $$;
drop trigger if exists doredor_notify_dm on public.doredor_dms;
create trigger doredor_notify_dm after insert on public.doredor_dms
  for each row execute function public.doredor_on_dm();

-- Takip: takip edilene.
create or replace function public.doredor_on_follow() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform doredor_notify(new.followee, new.follower, 'follow', null, null, null);
  exception when others then
    raise warning 'doredor bildirim (takip) atlandı: %', sqlerrm;
  end;
  return new;
end $$;
drop trigger if exists doredor_notify_follow on public.doredor_follows;
create trigger doredor_notify_follow after insert on public.doredor_follows
  for each row execute function public.doredor_on_follow();

revoke execute on function public.doredor_on_comment() from public, anon, authenticated;
revoke execute on function public.doredor_on_comment_like() from public, anon, authenticated;
revoke execute on function public.doredor_on_dm() from public, anon, authenticated;
revoke execute on function public.doredor_on_follow() from public, anon, authenticated;

-- Telefon kaydı: Android uygulaması, uygulama kapalıyken bildirimleri bu gizli anahtarla çeker.
-- Anahtarın kendisi saklanmaz, yalnızca özeti (sha256) tutulur.
create table if not exists public.doredor_devices (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  secret_hash text not null unique,
  platform    text not null default 'android' check (char_length(platform) <= 20),
  types       text[] not null default array['reply', 'comment', 'comment_like', 'dm', 'follow'],
  last_id     bigint not null default 0,
  created_at  timestamptz not null default now(),
  last_seen   timestamptz
);
create index if not exists doredor_devices_user_idx on public.doredor_devices (user_id);
alter table public.doredor_devices enable row level security;
revoke all on public.doredor_devices from anon, authenticated;

create or replace function public.doredor_device_register(p_platform text default 'android', p_types text[] default null)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare s text := encode(extensions.gen_random_bytes(32), 'hex'); u uuid := auth.uid();
begin
  if u is null then raise exception 'Giriş yapmalısın.'; end if;
  -- Kişi başına en fazla 10 cihaz: fazlası en eskisinden silinir.
  delete from doredor_devices where id in (
    select id from doredor_devices where user_id = u order by coalesce(last_seen, created_at) desc offset 9);
  insert into doredor_devices (user_id, secret_hash, platform, types, last_id)
  values (u, encode(extensions.digest(s, 'sha256'), 'hex'), left(coalesce(p_platform, 'android'), 20),
          coalesce(p_types, array['reply', 'comment', 'comment_like', 'dm', 'follow']),
          coalesce((select max(id) from doredor_notifications where user_id = u), 0));
  return s;
end $$;
revoke execute on function public.doredor_device_register(text, text[]) from public, anon;
grant execute on function public.doredor_device_register(text, text[]) to authenticated;

create or replace function public.doredor_device_prefs(p_secret text, p_types text[])
returns void language sql security definer set search_path = public, extensions as $$
  update doredor_devices set types = coalesce(p_types, '{}')
  where secret_hash = encode(extensions.digest(coalesce(p_secret, ''), 'sha256'), 'hex');
$$;

create or replace function public.doredor_device_pull(p_secret text)
returns json language plpgsql security definer set search_path = public, extensions as $$
declare d doredor_devices; mx bigint; out json;
begin
  select * into d from doredor_devices where secret_hash = encode(extensions.digest(coalesce(p_secret, ''), 'sha256'), 'hex');
  if not found then return json_build_object('ok', false); end if;
  select coalesce(max(n.id), d.last_id) into mx from doredor_notifications n where n.user_id = d.user_id and n.id > d.last_id;
  select coalesce(json_agg(x order by x.id), '[]'::json) into out from (
    select n.id, n.type, p.username as actor_name, n.actor, n.body, n.track_id, t.title as track_title, n.created_at
    from doredor_notifications n
    left join doredor_profiles p on p.user_id = n.actor
    left join doredor_tracks t on t.id = n.track_id
    where n.user_id = d.user_id and n.id > d.last_id and n.read_at is null and n.type = any (d.types)
    order by n.id desc limit 20) x;
  update doredor_devices set last_id = mx, last_seen = now() where id = d.id;
  return json_build_object('ok', true, 'items', out);
end $$;

create or replace function public.doredor_device_unregister(p_secret text)
returns void language sql security definer set search_path = public, extensions as $$
  delete from doredor_devices where secret_hash = encode(extensions.digest(coalesce(p_secret, ''), 'sha256'), 'hex');
$$;

revoke execute on function public.doredor_device_prefs(text, text[]) from public;
revoke execute on function public.doredor_device_pull(text) from public;
revoke execute on function public.doredor_device_unregister(text) from public;
grant execute on function public.doredor_device_prefs(text, text[]) to anon, authenticated;
grant execute on function public.doredor_device_pull(text) to anon, authenticated;
grant execute on function public.doredor_device_unregister(text) to anon, authenticated;

-- ===== 20261210_doredor_lyrics.sql =====
-- Doredor: şarkı sözleri. Şarkılara isteğe bağlı bir "sözler" alanı ekler; yalnızca şarkının sahibi düzenleyebilir.
-- Mevcut şarkılara dokunmaz (alan boş başlar). Tekrar çalıştırmak güvenlidir.
alter table public.doredor_tracks add column if not exists lyrics text
  check (lyrics is null or char_length(lyrics) <= 6000);
grant select (lyrics) on public.doredor_tracks to anon, authenticated;
grant insert (lyrics), update (lyrics) on public.doredor_tracks to authenticated;
drop policy if exists "doredor: sahibi sozleri gunceller" on public.doredor_tracks;
create policy "doredor: sahibi sozleri gunceller" on public.doredor_tracks
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

