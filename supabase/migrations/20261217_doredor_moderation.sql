-- İçerik denetimi: şikâyet kuyruğu, 3 farklı şikâyette otomatik gizleme, küfür maskeleme, hesap askıya alma
-- ===== Şikâyetler =====
alter table doredor_reports add column if not exists resolved_at timestamptz,
  add column if not exists resolved_by uuid,
  add column if not exists action text;
alter table doredor_reports drop constraint if exists doredor_reports_target_type_check;
alter table doredor_reports add constraint doredor_reports_target_type_check
  check (target_type = any (array['profile','track','comment','message','post','room_message','story']));
create unique index if not exists doredor_reports_once on doredor_reports(reporter, target_type, target_id) where resolved_at is null;
create index if not exists doredor_reports_open on doredor_reports(target_type, target_id) where resolved_at is null;

-- ===== Gizleme bayrağı =====
-- Not: politikada alt sorgu (select ...) kullanılmaz; kendi tablosunu sorgulayan ekleme politikalarıyla özyineleme hatası verir.
grant execute on function doredor_is_admin() to anon, authenticated;
alter table doredor_tracks add column if not exists hidden boolean not null default false;
alter table doredor_comments add column if not exists hidden boolean not null default false;
alter table doredor_posts add column if not exists hidden boolean not null default false;

drop policy if exists mod_hide on doredor_tracks;
create policy mod_hide on doredor_tracks as restrictive for select to public
  using (not hidden or user_id = auth.uid() or doredor_is_admin());
drop policy if exists mod_hide on doredor_comments;
create policy mod_hide on doredor_comments as restrictive for select to public
  using (not hidden or user_id = auth.uid() or doredor_is_admin());
drop policy if exists mod_hide on doredor_posts;
create policy mod_hide on doredor_posts as restrictive for select to public
  using (not hidden or user_id = auth.uid() or doredor_is_admin());

-- ===== Askıya alma =====
create table if not exists doredor_bans (
  user_id uuid primary key references auth.users(id) on delete cascade,
  until timestamptz not null,
  reason text check (reason is null or char_length(reason) <= 200),
  by_admin uuid,
  created_at timestamptz not null default now());
alter table doredor_bans enable row level security;
drop policy if exists ban_sel on doredor_bans;
create policy ban_sel on doredor_bans for select to authenticated using (user_id = auth.uid() or doredor_is_admin());
revoke all on doredor_bans from anon, authenticated;
grant select on doredor_bans to authenticated;

create or replace function doredor_ban_guard() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare u timestamptz;
begin
  if auth.uid() is null or doredor_is_admin() then return new; end if;
  select until into u from doredor_bans where user_id = auth.uid() and until > now();
  if found then
    raise exception 'Hesabın % tarihine kadar askıya alındı', to_char(u at time zone 'Europe/Istanbul', 'DD.MM.YYYY HH24:MI') using errcode = 'P0001';
  end if;
  return new;
end $$;

do $$ declare t text; begin
  foreach t in array array['doredor_tracks','doredor_comments','doredor_messages','doredor_room_messages','doredor_dms','doredor_posts','doredor_post_comments','doredor_stories','doredor_rooms'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists doredor_ban_guard on %I', t);
      execute format('create trigger doredor_ban_guard before insert on %I for each row execute function doredor_ban_guard()', t);
    end if;
  end loop;
end $$;

-- ===== Küfür maskeleme =====
create table if not exists doredor_badwords (pat text primary key);
alter table doredor_badwords enable row level security;
revoke all on doredor_badwords from anon, authenticated;
insert into doredor_badwords (pat) values
 ('amk'),('amq'),('aq'),('amına[a-zçğıöşü]*'),('amina[a-zçğıöşü]*'),('amını[a-zçğıöşü]*'),('amcık[a-zçğıöşü]*'),('amcik[a-zçğıöşü]*'),
 ('orospu[a-zçğıöşü]*'),('oç'),('piç'),('piçler'),('piçlik'),('sik'),('sikerim'),('sikeyim'),('siktir[a-zçğıöşü]*'),('sikik'),('sikiş[a-zçğıöşü]*'),('sikim'),
 ('yarrak[a-zçğıöşü]*'),('yarak'),('dalyarak[a-zçğıöşü]*'),('taşşak[a-zçğıöşü]*'),('taşak[a-zçğıöşü]*'),('göt'),('götveren[a-zçğıöşü]*'),('götlek'),
 ('kahpe[a-zçğıöşü]*'),('pezevenk[a-zçğıöşü]*'),('ibne[a-zçğıöşü]*'),('yavşak[a-zçğıöşü]*'),('gavat[a-zçğıöşü]*'),('kaltak[a-zçğıöşü]*'),('puşt[a-zçğıöşü]*'),('şerefsiz[a-zçğıöşü]*'),
 ('fuck[a-z]*'),('motherfuck[a-z]*'),('shit'),('bitch[a-z]*'),('cunt[a-z]*'),('nigg[a-z]*'),('faggot[a-z]*'),('asshole[a-z]*')
on conflict do nothing;

create or replace function doredor_clean(p text) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare re text;
begin
  if p is null or p = '' then return p; end if;
  select string_agg(pat, '|') into re from doredor_badwords;
  if re is null then return p; end if;
  return regexp_replace(p, '(?<![a-zçğıöşü0-9])(' || re || ')(?![a-zçğıöşü0-9])', '***', 'gi');
end $$;

create or replace function doredor_clean_trg() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if TG_TABLE_NAME = 'doredor_posts' then new.caption := doredor_clean(new.caption);
  elsif TG_TABLE_NAME = 'doredor_stories' then new.caption := doredor_clean(new.caption);
  elsif TG_TABLE_NAME = 'doredor_profiles' then new.bio := doredor_clean(new.bio);
  else new.body := doredor_clean(new.body); end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['doredor_comments','doredor_messages','doredor_room_messages','doredor_post_comments','doredor_posts','doredor_stories','doredor_profiles'] loop
    execute format('drop trigger if exists doredor_clean on %I', t);
    execute format('create trigger doredor_clean before insert or update on %I for each row execute function doredor_clean_trg()', t);
  end loop;
end $$;

-- Kullanıcı adında küfür olamaz
create or replace function doredor_uname_guard() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare re text;
begin
  select string_agg(pat, '|') into re from doredor_badwords;
  if re is not null and new.username ~* ('(^|[^a-zçğıöşü])(' || re || ')([^a-zçğıöşü]|$)') then
    raise exception 'Bu kullanıcı adı kullanılamaz' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists doredor_uname_guard on doredor_profiles;
create trigger doredor_uname_guard before insert or update of username on doredor_profiles for each row execute function doredor_uname_guard();

-- ===== Şikâyet tetikleyicisi: günlük sınır + 3 farklı kişi → otomatik gizle =====
create or replace function doredor_report_trg() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  if (select count(*) from doredor_reports where reporter = new.reporter and created_at > now() - interval '1 day') >= 30 then
    raise exception 'Bugün çok fazla şikâyet gönderdin' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists doredor_report_limit on doredor_reports;
create trigger doredor_report_limit before insert on doredor_reports for each row execute function doredor_report_trg();

create or replace function doredor_report_after() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  select count(distinct reporter) into n from doredor_reports
   where target_type = new.target_type and target_id = new.target_id and resolved_at is null;
  if n >= 3 then
    begin
      if new.target_type = 'track' then update doredor_tracks set hidden = true where id = new.target_id::uuid;
      elsif new.target_type = 'comment' then update doredor_comments set hidden = true where id = new.target_id::uuid;
      elsif new.target_type = 'post' then update doredor_posts set hidden = true where id = new.target_id::uuid;
      end if;
    exception when others then null; end;
  end if;
  return null;
end $$;
drop trigger if exists doredor_report_after on doredor_reports;
create trigger doredor_report_after after insert on doredor_reports for each row execute function doredor_report_after();

-- ===== Yönetici: kuyruk, işlem, askıya alma =====
create or replace function doredor_mod_target(p_type text, p_id text) returns json language plpgsql stable security definer set search_path to 'public' as $$
declare j json;
begin
  if p_type = 'track' then select json_build_object('owner', user_id, 'title', title, 'hidden', hidden, 'track_id', id) into j from doredor_tracks where id = p_id::uuid;
  elsif p_type = 'comment' then select json_build_object('owner', user_id, 'body', body, 'hidden', hidden, 'track_id', track_id) into j from doredor_comments where id = p_id::uuid;
  elsif p_type = 'post' then select json_build_object('owner', user_id, 'body', caption, 'image', image_url, 'hidden', hidden) into j from doredor_posts where id = p_id::uuid;
  elsif p_type = 'profile' then select json_build_object('owner', user_id, 'body', bio, 'image', avatar_url) into j from doredor_profiles where user_id = p_id::uuid;
  elsif p_type = 'message' then select json_build_object('owner', user_id, 'body', body) into j from doredor_messages where id = p_id::bigint;
  elsif p_type = 'room_message' then select json_build_object('owner', user_id, 'body', body, 'room_id', room_id) into j from doredor_room_messages where id = p_id::bigint;
  elsif p_type = 'story' then select json_build_object('owner', user_id, 'body', caption, 'kind', kind) into j from doredor_stories where id = p_id::uuid;
  end if;
  return j;
exception when others then return null;
end $$;

create or replace function doredor_mod_queue() returns json language plpgsql stable security definer set search_path to 'public' as $$
declare res json;
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  select coalesce(json_agg(x order by x.n desc, x.last desc), '[]'::json) into res from (
    select q.*, (q.t->>'owner') owner, p.username owner_name, b.until ban_until from (
      select r.target_type, r.target_id, count(distinct r.reporter)::int n, max(r.created_at) last,
        array_agg(distinct r.reason) reasons,
        (array_remove(array_agg(r.details order by r.created_at desc), null))[1:3] details,
        doredor_mod_target(r.target_type, r.target_id) t
      from doredor_reports r where r.resolved_at is null group by r.target_type, r.target_id) q
    left join doredor_profiles p on p.user_id = (q.t->>'owner')::uuid
    left join doredor_bans b on b.user_id = (q.t->>'owner')::uuid and b.until > now()
    limit 200) x;
  return res;
end $$;

create or replace function doredor_mod_act(p_type text, p_id text, p_action text) returns void language plpgsql security definer set search_path to 'public' as $$
declare t json := doredor_mod_target(p_type, p_id); own uuid;
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  if p_action not in ('dismiss','remove') then raise exception 'Geçersiz işlem'; end if;
  own := (t->>'owner')::uuid;
  if p_action = 'dismiss' then
    if p_type = 'track' then update doredor_tracks set hidden = false where id = p_id::uuid;
    elsif p_type = 'comment' then update doredor_comments set hidden = false where id = p_id::uuid;
    elsif p_type = 'post' then update doredor_posts set hidden = false where id = p_id::uuid; end if;
  else
    if p_type = 'track' then update doredor_tracks set hidden = true where id = p_id::uuid;
    elsif p_type = 'comment' then update doredor_comments set hidden = true where id = p_id::uuid;
    elsif p_type = 'post' then update doredor_posts set hidden = true where id = p_id::uuid;
    elsif p_type = 'profile' then update doredor_profiles set bio = null, avatar_url = null where user_id = p_id::uuid;
    elsif p_type = 'message' then delete from doredor_messages where id = p_id::bigint;
    elsif p_type = 'room_message' then delete from doredor_room_messages where id = p_id::bigint;
    elsif p_type = 'story' then delete from doredor_stories where id = p_id::uuid; end if;
    if own is not null then
      begin perform doredor_notify(own, auth.uid(), 'mod', null, null,
        case p_type when 'track' then 'Bir şarkın kurallara aykırı bulunduğu için kaldırıldı'
          when 'profile' then 'Profil fotoğrafın ve açıklaman kurallara aykırı bulunduğu için kaldırıldı'
          else 'Bir paylaşımın kurallara aykırı bulunduğu için kaldırıldı' end);
      exception when others then null; end;
    end if;
  end if;
  update doredor_reports set resolved_at = now(), resolved_by = auth.uid(), action = p_action
   where target_type = p_type and target_id = p_id and resolved_at is null;
end $$;

create or replace function doredor_ban_user(p_user uuid, p_days int, p_reason text) returns timestamptz language plpgsql security definer set search_path to 'public' as $$
declare u timestamptz;
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  if exists (select 1 from doredor_admins where user_id = p_user) then raise exception 'Yönetici askıya alınamaz'; end if;
  if coalesce(p_days, 0) <= 0 then delete from doredor_bans where user_id = p_user; return null; end if;
  u := now() + make_interval(days => least(p_days, 36500));
  insert into doredor_bans (user_id, until, reason, by_admin) values (p_user, u, nullif(btrim(coalesce(p_reason,'')),''), auth.uid())
    on conflict (user_id) do update set until = excluded.until, reason = excluded.reason, by_admin = excluded.by_admin, created_at = now();
  begin perform doredor_notify(p_user, auth.uid(), 'mod', null, null,
    left('Hesabın ' || case when p_days >= 36500 then 'süresiz' else p_days || ' gün' end || ' askıya alındı' || coalesce(': ' || nullif(btrim(p_reason),''), ''), 140));
  exception when others then null; end;
  return u;
end $$;

revoke all on function doredor_mod_target(text,text), doredor_mod_queue(), doredor_mod_act(text,text,text), doredor_ban_user(uuid,int,text), doredor_clean(text) from public, anon;
grant execute on function doredor_mod_queue(), doredor_mod_act(text,text,text), doredor_ban_user(uuid,int,text) to authenticated;

alter table doredor_notifications drop constraint if exists doredor_notifications_type_check;
alter table doredor_notifications add constraint doredor_notifications_type_check check (type = any (array['reply','comment','comment_like','dm','follow','donate','anon','mention','remix','verify','mod']));
