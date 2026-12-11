-- Kazançlar ve para çekme: bağışla gelen jetonlar 60 gün sonra çekilebilir. 100 jeton = 20 TL, en az 1.000 jeton.
alter table public.doredor_coin_tx drop constraint doredor_coin_tx_kind_check;
alter table public.doredor_coin_tx add constraint doredor_coin_tx_kind_check
  check (kind in ('buy','donate_out','donate_in','store','room_boost','gift','payout','payout_refund'));

create table if not exists public.doredor_admins (user_id uuid primary key references auth.users(id) on delete cascade);
alter table public.doredor_admins enable row level security;
revoke all on public.doredor_admins from anon, authenticated;
insert into public.doredor_admins (user_id) values ('2e48a560-8278-4340-9b4a-ca2f2e0b3002') on conflict do nothing;
create or replace function public.doredor_is_admin() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from doredor_admins where user_id = auth.uid()) $$;

create table if not exists public.doredor_payouts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  coins integer not null check (coins > 0),
  amount_try numeric(12,2) not null,
  iban text not null, holder text not null,
  status text not null default 'pending' check (status in ('pending','paid','rejected')),
  note text, created_at timestamptz not null default now(), processed_at timestamptz);
create index if not exists doredor_payouts_user on public.doredor_payouts (user_id, created_at desc);
alter table public.doredor_payouts enable row level security;
create policy "doredor: kendi çekim taleplerini görür" on public.doredor_payouts for select using (user_id = (select auth.uid()) or doredor_is_admin());
revoke insert, update, delete on public.doredor_payouts from anon, authenticated;
grant select on public.doredor_payouts to authenticated;

create or replace function public.doredor_payout_cfg() returns json language sql immutable as $$
  select json_build_object('rate', 0.20, 'min', 1000, 'hold_days', 60) $$;

create or replace function public.doredor_earnings() returns json
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); tot int; mat int; req int; wal int; nxt timestamptz; pend int; paid numeric;
begin
  if me is null then raise exception 'Giriş gerekli'; end if;
  select coalesce(sum(delta),0), coalesce(sum(delta) filter (where created_at <= now() - interval '60 days'),0),
         min(created_at) filter (where created_at > now() - interval '60 days')
    into tot, mat, nxt from doredor_coin_tx where user_id = me and kind = 'donate_in';
  select coalesce(sum(coins) filter (where status in ('pending','paid')),0), coalesce(sum(coins) filter (where status = 'pending'),0),
         coalesce(sum(amount_try) filter (where status = 'paid'),0)
    into req, pend, paid from doredor_payouts where user_id = me;
  select coalesce(coins,0) into wal from doredor_wallets where user_id = me;
  return json_build_object('received', tot, 'matured', mat, 'locked', tot - mat,
    'withdrawable', greatest(0, least(mat - req, coalesce(wal,0))), 'pending', pend, 'paid_try', paid,
    'next_unlock', nxt + interval '60 days', 'rate', 0.20, 'min', 1000, 'hold_days', 60);
end $$;
revoke execute on function public.doredor_earnings() from public, anon;
grant execute on function public.doredor_earnings() to authenticated;

-- TR IBAN doğrulama (mod 97)
create or replace function public.doredor_iban_ok(p text) returns boolean language plpgsql immutable as $$
declare s text := upper(regexp_replace(coalesce(p,''), '\s', '', 'g')); r text := ''; c text; m int := 0;
begin
  if s !~ '^TR[0-9]{24}$' then return false; end if;
  s := substr(s, 5) || substr(s, 1, 4);
  foreach c in array regexp_split_to_array(s, '') loop
    if c ~ '[A-Z]' then r := r || (ascii(c) - 55)::text; else r := r || c; end if;
  end loop;
  foreach c in array regexp_split_to_array(r, '') loop m := (m * 10 + c::int) % 97; end loop;
  return m = 1;
end $$;

create or replace function public.doredor_request_payout(p_coins integer, p_iban text, p_holder text) returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); e json; ib text := upper(regexp_replace(coalesce(p_iban,''), '\s', '', 'g')); h text := btrim(coalesce(p_holder,'')); pid uuid := gen_random_uuid(); amt numeric;
begin
  if me is null then raise exception 'Giriş gerekli'; end if;
  if exists (select 1 from doredor_payouts where user_id = me and status = 'pending') then raise exception 'Zaten bekleyen bir çekim talebin var' using errcode = 'P0001'; end if;
  if not doredor_iban_ok(ib) then raise exception 'IBAN geçersiz' using errcode = 'P0001'; end if;
  if char_length(h) not between 3 and 80 then raise exception 'Hesap sahibinin adını yaz' using errcode = 'P0001'; end if;
  e := doredor_earnings();
  if p_coins is null or p_coins < 1000 then raise exception 'En az 1.000 jeton çekebilirsin' using errcode = 'P0001'; end if;
  if p_coins > (e->>'withdrawable')::int then raise exception 'Çekilebilir bakiyen yetmiyor' using errcode = 'P0001'; end if;
  amt := round(p_coins * 0.20, 2);
  perform doredor_spend(me, p_coins, 'payout', null, pid::text);
  insert into doredor_payouts (id, user_id, coins, amount_try, iban, holder) values (pid, me, p_coins, amt, ib, h);
  return json_build_object('id', pid, 'amount_try', amt);
end $$;
revoke execute on function public.doredor_request_payout(integer, text, text) from public, anon;
grant execute on function public.doredor_request_payout(integer, text, text) to authenticated;

-- Kullanıcı bekleyen talebini iptal edebilir (jetonlar geri yüklenir)
create or replace function public.doredor_cancel_payout(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p doredor_payouts;
begin
  select * into p from doredor_payouts where id = p_id and user_id = auth.uid() and status = 'pending' for update;
  if not found then raise exception 'Talep bulunamadı' using errcode = 'P0001'; end if;
  update doredor_payouts set status = 'rejected', note = 'Kullanıcı iptal etti', processed_at = now() where id = p_id;
  update doredor_wallets set coins = coins + p.coins, updated_at = now() where user_id = p.user_id;
  insert into doredor_coin_tx (user_id, delta, kind, ref) values (p.user_id, p.coins, 'payout_refund', p.id::text);
end $$;
revoke execute on function public.doredor_cancel_payout(uuid) from public, anon;
grant execute on function public.doredor_cancel_payout(uuid) to authenticated;

-- Yönetici: talepleri gör, ödendi işaretle ya da reddet (reddedince jetonlar iade)
create or replace function public.doredor_admin_payouts() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not doredor_is_admin() then raise exception 'Yetkin yok'; end if;
  return coalesce((select json_agg(x order by x.created_at desc) from (
    select p.*, pr.username from doredor_payouts p left join doredor_profiles pr on pr.user_id = p.user_id
    order by (p.status = 'pending') desc, p.created_at desc limit 200) x), '[]'::json);
end $$;
create or replace function public.doredor_admin_payout_set(p_id uuid, p_status text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p doredor_payouts;
begin
  if not doredor_is_admin() then raise exception 'Yetkin yok'; end if;
  if p_status not in ('paid','rejected') then raise exception 'Geçersiz durum'; end if;
  select * into p from doredor_payouts where id = p_id and status = 'pending' for update;
  if not found then raise exception 'Bekleyen talep bulunamadı' using errcode = 'P0001'; end if;
  update doredor_payouts set status = p_status, note = p_note, processed_at = now() where id = p_id;
  if p_status = 'rejected' then
    update doredor_wallets set coins = coins + p.coins, updated_at = now() where user_id = p.user_id;
    insert into doredor_coin_tx (user_id, delta, kind, ref) values (p.user_id, p.coins, 'payout_refund', p.id::text);
  end if;
  begin perform doredor_notify(p.user_id, auth.uid(), 'donate', null, null,
    case when p_status = 'paid' then 'Çekim talebin ödendi: ' || p.amount_try || ' TL' else 'Çekim talebin reddedildi, jetonların iade edildi' || coalesce(' · ' || p_note, '') end);
  exception when others then null; end;
end $$;
revoke execute on function public.doredor_admin_payouts() from public, anon;
grant execute on function public.doredor_admin_payouts() to authenticated;
revoke execute on function public.doredor_admin_payout_set(uuid, text, text) from public, anon;
grant execute on function public.doredor_admin_payout_set(uuid, text, text) to authenticated;
revoke execute on function public.doredor_is_admin() from public, anon;
grant execute on function public.doredor_is_admin() to authenticated;
