-- VIP üyelik (3 seviye, 30 gün, jetonla), onaylı hesap başvurusu, 2FA (aal2) şartı
alter table doredor_profiles add column if not exists verified boolean not null default false,
  add column if not exists vip_tier smallint not null default 0,
  add column if not exists vip_until timestamptz;

create or replace function doredor_vip_of(p_user uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select coalesce((select vip_tier from doredor_profiles where user_id = p_user and vip_until > now()), 0) $$;

create or replace function doredor_aal_ok() returns boolean language sql stable security definer set search_path to 'public' as $$
  select auth.uid() is null
      or coalesce(auth.jwt()->>'aal','aal1') = 'aal2'
      or not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') $$;
revoke all on function doredor_aal_ok() from public, anon;
grant execute on function doredor_aal_ok() to authenticated;

create or replace function public.doredor_spend(p_user uuid, p_amount integer, p_kind text, p_other uuid, p_ref text)
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare left_ integer;
begin
  if p_user = auth.uid() and not doredor_aal_ok() then
    raise exception 'İki adımlı doğrulama kodu gerekli' using errcode = 'P0001';
  end if;
  update doredor_wallets set coins = coins - p_amount, updated_at = now()
   where user_id = p_user and coins >= p_amount returning coins into left_;
  if not found then raise exception 'Yetersiz jeton' using errcode = 'P0001'; end if;
  insert into doredor_coin_tx (user_id, delta, kind, other, ref) values (p_user, -p_amount, p_kind, p_other, p_ref);
  if p_amount > 0 then perform doredor_add_xp(p_user, p_amount, 0); end if;
  return left_;
end $function$;

create or replace function doredor_vip_price(p_tier int) returns int language sql immutable as $$
  select case p_tier when 1 then 1200 when 2 then 2200 when 3 then 3900 end $$;

create or replace function doredor_lv_disc(p_user uuid) returns integer language sql stable security definer set search_path to 'public' as $$
  select greatest(
    case when doredor_my_lv(p_user) >= 40 then 10 when doredor_my_lv(p_user) >= 25 then 5 else 0 end,
    case doredor_vip_of(p_user) when 3 then 15 when 2 then 10 when 1 then 5 else 0 end) $$;

-- Aynı seviye: süre +30 gün. Yükseltme: kalan süre fiyat oranıyla yeni seviyeye çevrilir +30 gün. Düşürme yok.
create or replace function doredor_buy_vip(p_tier int) returns json language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); price int := doredor_vip_price(p_tier); cur int; old_end timestamptz; ends timestamptz; left_ int;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if price is null then raise exception 'Gecersiz paket' using errcode = 'P0001'; end if;
  select case when vip_until > now() then vip_tier else 0 end, vip_until into cur, old_end
    from doredor_profiles where user_id = me for update;
  if not found then raise exception 'Profil gerekli' using errcode = 'P0001'; end if;
  if p_tier < cur then raise exception 'Daha düşük bir pakete geçemezsin; mevcut paketini uzatabilirsin' using errcode = 'P0001'; end if;
  left_ := doredor_spend(me, price, 'store', null, 'vip:' || p_tier);
  if cur = 0 then ends := now() + interval '30 days';
  elsif cur = p_tier then ends := old_end + interval '30 days';
  else ends := now() + (old_end - now()) * (doredor_vip_price(cur)::float8 / price) + interval '30 days'; end if;
  update doredor_profiles set vip_tier = p_tier, vip_until = ends where user_id = me;
  insert into doredor_subs (user_id, plan, starts_at, ends_at, boost_credits)
    values (me, 'premium', now(), ends, case p_tier when 3 then 8 when 2 then 5 else 3 end);
  if p_tier >= 2 then
    insert into doredor_subs (user_id, plan, starts_at, ends_at, boost_credits)
      values (me, case when p_tier = 3 then 'room10' else 'room6' end, now(), ends, 0);
  end if;
  return json_build_object('coins', left_, 'tier', p_tier, 'until', ends);
end $$;
revoke all on function doredor_buy_vip(int) from public, anon;
grant execute on function doredor_buy_vip(int) to authenticated;

create or replace function public.doredor_daily_claim()
 returns json language plpgsql security definer set search_path to 'public' as $function$
declare me uuid := auth.uid(); today date := (now() at time zone 'Europe/Istanbul')::date; r doredor_streaks; s integer; rew integer; left_ integer; vb integer;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if not exists (select 1 from doredor_profiles where user_id = me) then raise exception 'Profil gerekli'; end if;
  select * into r from doredor_streaks where user_id = me for update;
  if found and r.last_day = today then
    return json_build_object('claimed', false, 'streak', r.streak, 'best', r.best, 'next', doredor_daily_reward(r.streak + 1));
  end if;
  s := case when found and r.last_day = today - 1 then r.streak + 1 else 1 end;
  vb := case doredor_vip_of(me) when 3 then 50 when 2 then 25 when 1 then 10 else 0 end;
  rew := doredor_daily_reward(s) + vb;
  insert into doredor_streaks (user_id, last_day, streak, best) values (me, today, s, s)
    on conflict (user_id) do update set last_day = today, streak = s, best = greatest(doredor_streaks.best, s);
  insert into doredor_wallets (user_id, coins, received) values (me, rew, 0)
    on conflict (user_id) do update set coins = doredor_wallets.coins + rew, updated_at = now() returning coins into left_;
  insert into doredor_coin_tx (user_id, delta, kind, ref) values (me, rew, 'daily', today::text);
  perform doredor_add_xp(me, 10, 0);
  return json_build_object('claimed', true, 'streak', s, 'best', greatest(coalesce(r.best, 0), s), 'reward', rew, 'vip', vb, 'coins', left_, 'next', doredor_daily_reward(s + 1));
end $function$;

create table if not exists doredor_verify_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null default 'artist' check (kind in ('artist','creator','public')),
  links text check (links is null or char_length(links) <= 400),
  note text check (note is null or char_length(note) <= 400),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  admin_note text check (admin_note is null or char_length(admin_note) <= 200),
  created_at timestamptz not null default now(),
  decided_at timestamptz);
create unique index if not exists doredor_verify_one_pending on doredor_verify_requests(user_id) where status = 'pending';
alter table doredor_verify_requests enable row level security;
drop policy if exists vr_sel on doredor_verify_requests;
create policy vr_sel on doredor_verify_requests for select to authenticated using (user_id = auth.uid() or doredor_is_admin());
revoke all on doredor_verify_requests from anon, authenticated;
grant select on doredor_verify_requests to authenticated;

create or replace function doredor_verify_apply(p_kind text, p_links text, p_note text) returns uuid language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); p doredor_profiles; nid uuid;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  select * into p from doredor_profiles where user_id = me;
  if not found then raise exception 'Önce profilini oluştur' using errcode = 'P0001'; end if;
  if p.verified then raise exception 'Hesabın zaten onaylı' using errcode = 'P0001'; end if;
  if p.avatar_url is null then raise exception 'Önce bir profil fotoğrafı ekle' using errcode = 'P0001'; end if;
  if p.created_at > now() - interval '7 days' then raise exception 'Hesabın en az 7 günlük olmalı' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_tracks where user_id = me) then raise exception 'En az bir şarkı yüklemiş olmalısın' using errcode = 'P0001'; end if;
  if exists (select 1 from doredor_verify_requests where user_id = me and status = 'pending') then raise exception 'Zaten inceleme bekleyen bir başvurun var' using errcode = 'P0001'; end if;
  if exists (select 1 from doredor_verify_requests where user_id = me and status = 'rejected' and decided_at > now() - interval '30 days') then
    raise exception 'Reddedilen başvurundan sonra 30 gün beklemelisin' using errcode = 'P0001'; end if;
  insert into doredor_verify_requests (user_id, kind, links, note)
    values (me, coalesce(nullif(p_kind,''),'artist'), nullif(btrim(coalesce(p_links,'')),''), nullif(btrim(coalesce(p_note,'')),'')) returning id into nid;
  return nid;
end $$;

create or replace function doredor_verify_decide(p_id uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path to 'public' as $$
declare r doredor_verify_requests;
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  update doredor_verify_requests set status = case when p_ok then 'approved' else 'rejected' end, admin_note = nullif(btrim(coalesce(p_note,'')),''), decided_at = now()
    where id = p_id and status = 'pending' returning * into r;
  if not found then raise exception 'Başvuru bulunamadı'; end if;
  update doredor_profiles set verified = p_ok where user_id = r.user_id;
  begin perform doredor_notify(r.user_id, auth.uid(), 'verify', null, null,
    case when p_ok then 'Hesabın onaylandı ✓' else left('Onay başvurun reddedildi' || coalesce(': ' || r.admin_note, ''), 140) end);
  exception when others then null; end;
end $$;

create or replace function doredor_verify_set(p_user uuid, p_on boolean) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  update doredor_profiles set verified = p_on where user_id = p_user;
end $$;

create or replace function doredor_verify_queue() returns json language plpgsql stable security definer set search_path to 'public' as $$
declare res json;
begin
  if not doredor_is_admin() then raise exception 'Yetki yok'; end if;
  select coalesce(json_agg(x order by x.created_at), '[]'::json) into res from (
    select r.id, r.user_id, r.kind, r.links, r.note, r.created_at, p.username, p.avatar_url,
      (select count(*) from doredor_tracks t where t.user_id = r.user_id)::int tracks,
      (select count(*) from doredor_follows f where f.followee = r.user_id)::int followers
    from doredor_verify_requests r join doredor_profiles p on p.user_id = r.user_id where r.status = 'pending') x;
  return res;
end $$;

revoke all on function doredor_verify_apply(text,text,text), doredor_verify_decide(uuid,boolean,text), doredor_verify_set(uuid,boolean), doredor_verify_queue(), doredor_vip_of(uuid) from public, anon;
grant execute on function doredor_verify_apply(text,text,text), doredor_verify_decide(uuid,boolean,text), doredor_verify_set(uuid,boolean), doredor_verify_queue(), doredor_vip_of(uuid) to authenticated;

alter table doredor_notifications drop constraint if exists doredor_notifications_type_check;
alter table doredor_notifications add constraint doredor_notifications_type_check check (type = any (array['reply','comment','comment_like','dm','follow','donate','anon','mention','remix','verify']));
