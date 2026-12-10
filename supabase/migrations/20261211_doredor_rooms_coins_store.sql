-- Doredor: jeton cüzdanı, paketler (jeton / premium / büyük oda), sesli odalar ve sohbeti,
-- mağaza (avatar çerçevesi, renkli mesaj, kıdem rozeti, isim efekti, yazı tipi) ve bağış.
-- Para yalnızca iyzico ödemesiyle (sunucu tarafında) jetona dönüşür; jeton hareketleri
-- yalnızca aşağıdaki güvenli fonksiyonlarla yapılır, istemci bakiyeyi doğrudan değiştiremez.

-- ---------- Katalog: satılan paketler ve fiyatları (TL) ----------
create table if not exists public.doredor_catalog (
  id        text primary key,
  kind      text not null check (kind in ('coins', 'sub')),
  label     text not null,
  price_try integer not null check (price_try > 0),
  coins     integer not null default 0,
  days      integer not null default 0,
  credits   integer not null default 0,   -- premium: ayda verilen boost hakkı
  sort      integer not null default 0
);
alter table public.doredor_catalog enable row level security;
drop policy if exists "doredor: katalog herkese açık" on public.doredor_catalog;
create policy "doredor: katalog herkese açık" on public.doredor_catalog for select using (true);
grant select on public.doredor_catalog to anon, authenticated;

insert into public.doredor_catalog (id, kind, label, price_try, coins, days, credits, sort) values
  ('c100',    'coins', '100 Jeton',                         49,  100, 0, 0, 1),
  ('c250',    'coins', '250 Jeton',                        119,  250, 0, 0, 2),
  ('c600',    'coins', '600 Jeton',                        249,  600, 0, 0, 3),
  ('c1500',   'coins', '1500 Jeton',                       549, 1500, 0, 0, 4),
  ('premium', 'sub',   'Doredor Premium (30 gün)',         199,    0, 30, 3, 10),
  ('room6',   'sub',   '6 Kişilik Oda Paketi (30 gün)',    149,    0, 30, 0, 11),
  ('room10',  'sub',   '10 Kişilik Oda Paketi (30 gün)',   249,    0, 30, 0, 12)
on conflict (id) do update set label = excluded.label, price_try = excluded.price_try, coins = excluded.coins,
  days = excluded.days, credits = excluded.credits, sort = excluded.sort, kind = excluded.kind;

-- ---------- Cüzdan ve hareket defteri ----------
create table if not exists public.doredor_wallets (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  coins      integer not null default 0 check (coins >= 0),
  received   integer not null default 0 check (received >= 0),   -- bağışlarla kazanılan toplam
  updated_at timestamptz not null default now()
);
alter table public.doredor_wallets enable row level security;
drop policy if exists "doredor: kendi cüzdanı" on public.doredor_wallets;
create policy "doredor: kendi cüzdanı" on public.doredor_wallets for select using (user_id = (select auth.uid()));
grant select on public.doredor_wallets to authenticated;

create table if not exists public.doredor_coin_tx (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  delta      integer not null,
  kind       text not null check (kind in ('buy', 'donate_out', 'donate_in', 'store', 'room_boost', 'gift')),
  other      uuid,
  ref        text,
  created_at timestamptz not null default now()
);
create index if not exists doredor_coin_tx_user on public.doredor_coin_tx (user_id, id desc);
alter table public.doredor_coin_tx enable row level security;
drop policy if exists "doredor: kendi hareketleri" on public.doredor_coin_tx;
create policy "doredor: kendi hareketleri" on public.doredor_coin_tx for select using (user_id = (select auth.uid()));
grant select on public.doredor_coin_tx to authenticated;

-- ---------- Siparişler (iyzico) ----------
create table if not exists public.doredor_orders (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references auth.users (id) on delete cascade,
  item          text not null references public.doredor_catalog (id),
  price_try     integer not null,
  status        text not null default 'pending' check (status in ('pending', 'paid', 'cancelled')),
  payment_token text,
  payment_ref   text,
  return_url    text,
  buyer         jsonb,
  paid_at       timestamptz,
  created_at    timestamptz not null default now()
);
create index if not exists doredor_orders_token on public.doredor_orders (payment_token);
alter table public.doredor_orders enable row level security;
drop policy if exists "doredor: kendi siparişleri" on public.doredor_orders;
create policy "doredor: kendi siparişleri" on public.doredor_orders for select using (user_id = (select auth.uid()));
grant select (id, item, price_try, status, paid_at, created_at, user_id) on public.doredor_orders to authenticated;

-- ---------- 30 günlük paketler ----------
create table if not exists public.doredor_subs (
  id            bigint generated always as identity primary key,
  user_id       uuid not null references auth.users (id) on delete cascade,
  plan          text not null check (plan in ('premium', 'room6', 'room10')),
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  boost_credits integer not null default 0 check (boost_credits >= 0),
  order_id      uuid references public.doredor_orders (id),
  created_at    timestamptz not null default now()
);
create index if not exists doredor_subs_user on public.doredor_subs (user_id, plan, ends_at desc);
alter table public.doredor_subs enable row level security;
drop policy if exists "doredor: kendi paketleri" on public.doredor_subs;
create policy "doredor: kendi paketleri" on public.doredor_subs for select using (user_id = (select auth.uid()));
grant select on public.doredor_subs to authenticated;

-- Kullanıcının şu an izin verilen en büyük oda boyutu
create or replace function public.doredor_room_limit(p_user uuid)
returns integer language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from doredor_subs where user_id = p_user and plan = 'room10' and ends_at > now()) then 10
    when exists (select 1 from doredor_subs where user_id = p_user and plan = 'room6' and ends_at > now()) then 6
    else 4 end;
$$;
revoke execute on function public.doredor_room_limit(uuid) from public, anon;
grant execute on function public.doredor_room_limit(uuid) to authenticated;

-- Ödeme doğrulanınca siparişi teslim eder (yalnızca ödeme fonksiyonu çağırır).
create or replace function public.doredor_fulfill_order(p_id uuid, p_ref text default null)
returns public.doredor_orders language plpgsql security definer set search_path = public as $$
declare o doredor_orders; c doredor_catalog; base timestamptz;
begin
  update doredor_orders set status = 'paid', paid_at = now(), payment_ref = p_ref
   where id = p_id and status = 'pending' returning * into o;
  if not found then raise exception 'Siparis bekleyen durumda degil'; end if;
  select * into c from doredor_catalog where id = o.item;
  if c.kind = 'coins' then
    insert into doredor_wallets (user_id, coins) values (o.user_id, c.coins)
      on conflict (user_id) do update set coins = doredor_wallets.coins + c.coins, updated_at = now();
    insert into doredor_coin_tx (user_id, delta, kind, ref) values (o.user_id, c.coins, 'buy', o.id::text);
  else
    select greatest(now(), coalesce(max(ends_at), now())) into base from doredor_subs where user_id = o.user_id and plan = c.id;
    insert into doredor_subs (user_id, plan, starts_at, ends_at, boost_credits, order_id)
      values (o.user_id, c.id, base, base + make_interval(days => c.days), c.credits, o.id);
  end if;
  return o;
end $$;
revoke execute on function public.doredor_fulfill_order(uuid, text) from public, anon, authenticated;
grant execute on function public.doredor_fulfill_order(uuid, text) to service_role;

-- Sipariş tutarı her zaman katalogdan gelir.
create or replace function public.doredor_order_price() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  select price_try into new.price_try from doredor_catalog where id = new.item;
  if new.price_try is null then raise exception 'Gecersiz urun'; end if;
  return new;
end $$;
drop trigger if exists doredor_order_price on public.doredor_orders;
create trigger doredor_order_price before insert on public.doredor_orders for each row execute function public.doredor_order_price();

-- ---------- Sesli odalar ----------
create table if not exists public.doredor_rooms (
  id            uuid primary key default gen_random_uuid(),
  owner         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name          text not null check (char_length(btrim(name)) between 2 and 40),
  topic         text not null default '' check (char_length(topic) <= 120),
  capacity      integer not null default 4 check (capacity in (4, 6, 10)),
  boosted_until timestamptz,
  last_active   timestamptz not null default now(),
  created_at    timestamptz not null default now()
);
create index if not exists doredor_rooms_list on public.doredor_rooms (boosted_until desc nulls last, last_active desc);
alter table public.doredor_rooms enable row level security;
drop policy if exists "doredor: odalar herkese açık" on public.doredor_rooms;
create policy "doredor: odalar herkese açık" on public.doredor_rooms for select using (true);
drop policy if exists "doredor: üye oda açar" on public.doredor_rooms;
create policy "doredor: üye oda açar" on public.doredor_rooms for insert to authenticated
  with check (owner = (select auth.uid()) and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid())));
drop policy if exists "doredor: sahibi düzenler" on public.doredor_rooms;
create policy "doredor: sahibi düzenler" on public.doredor_rooms for update to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));
drop policy if exists "doredor: sahibi siler" on public.doredor_rooms;
create policy "doredor: sahibi siler" on public.doredor_rooms for delete to authenticated using (owner = (select auth.uid()));
grant select on public.doredor_rooms to anon, authenticated;
grant insert (name, topic, capacity) on public.doredor_rooms to authenticated;
grant update (name, topic, capacity, last_active) on public.doredor_rooms to authenticated;
grant delete on public.doredor_rooms to authenticated;

-- Oda kuralları: boyut paketle sınırlı, kişi başı en fazla 3 oda, boost yalnızca fonksiyonla.
-- Güvenlik tanımlayıcı DEĞİL: böylece current_user, isteği yapan rolü gösterir
-- (boost fonksiyonu gibi sunucu içi işlemler kuralı atlar, istemci atlayamaz).
create or replace function public.doredor_room_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('anon', 'authenticated') then
    if new.capacity > doredor_room_limit(new.owner) then
      raise exception '% kişilik oda için oda paketi gerekli', new.capacity using errcode = 'P0001';
    end if;
    if tg_op = 'INSERT' then
      new.boosted_until := null;
      if (select count(*) from doredor_rooms where owner = new.owner) >= 3 then
        raise exception 'En fazla 3 oda açabilirsin' using errcode = 'P0001';
      end if;
    else
      new.boosted_until := old.boosted_until;
      new.owner := old.owner;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists doredor_room_guard on public.doredor_rooms;
create trigger doredor_room_guard before insert or update on public.doredor_rooms for each row execute function public.doredor_room_guard();

-- ---------- Oda sohbeti ----------
create table if not exists public.doredor_room_messages (
  id         bigint generated always as identity primary key,
  room_id    uuid not null references public.doredor_rooms (id) on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind       text not null default 'text' check (kind in ('text', 'donate')),
  body       text not null default '' check (char_length(body) <= 500),
  amount     integer,
  to_user    uuid,
  created_at timestamptz not null default now()
);
create index if not exists doredor_room_messages_room on public.doredor_room_messages (room_id, id desc);
alter table public.doredor_room_messages enable row level security;
drop policy if exists "doredor: oda sohbeti açık" on public.doredor_room_messages;
create policy "doredor: oda sohbeti açık" on public.doredor_room_messages for select using (true);
drop policy if exists "doredor: üye yazar" on public.doredor_room_messages;
create policy "doredor: üye yazar" on public.doredor_room_messages for insert to authenticated
  with check (user_id = (select auth.uid()) and kind = 'text' and char_length(btrim(body)) between 1 and 500
    and exists (select 1 from doredor_profiles p where p.user_id = (select auth.uid()))
    and not exists (select 1 from doredor_room_messages m where m.user_id = (select auth.uid()) and m.created_at > now() - interval '700 milliseconds'));
drop policy if exists "doredor: kendi mesajını ya da oda sahibi siler" on public.doredor_room_messages;
create policy "doredor: kendi mesajını ya da oda sahibi siler" on public.doredor_room_messages for delete to authenticated
  using (user_id = (select auth.uid()) or exists (select 1 from doredor_rooms r where r.id = room_id and r.owner = (select auth.uid())));
grant select on public.doredor_room_messages to anon, authenticated;
grant insert (room_id, body) on public.doredor_room_messages to authenticated;
grant delete on public.doredor_room_messages to authenticated;

-- ---------- Mağaza ----------
create table if not exists public.doredor_store_items (
  id       text primary key,
  category text not null check (category in ('frame', 'msg', 'badge', 'name', 'font')),
  name     text not null,
  price    integer not null check (price >= 0),
  data     jsonb not null default '{}',
  sort     integer not null default 0
);
alter table public.doredor_store_items enable row level security;
drop policy if exists "doredor: mağaza açık" on public.doredor_store_items;
create policy "doredor: mağaza açık" on public.doredor_store_items for select using (true);
grant select on public.doredor_store_items to anon, authenticated;

insert into public.doredor_store_items (id, category, name, price, sort) values
  ('frame_ocean',  'frame', 'Okyanus halkası',   150, 1),
  ('frame_gold',   'frame', 'Altın çerçeve',     300, 2),
  ('frame_neon',   'frame', 'Neon çerçeve',      300, 3),
  ('frame_fire',   'frame', 'Alev çerçeve',      450, 4),
  ('frame_rainbow','frame', 'Gökkuşağı',         600, 5),
  ('msg_teal',     'msg',   'Turkuaz mesaj',     120, 1),
  ('msg_gold',     'msg',   'Altın mesaj',       200, 2),
  ('msg_pink',     'msg',   'Pembe mesaj',       200, 3),
  ('msg_grad',     'msg',   'Gün batımı mesaj',  350, 4),
  ('badge_age',    'badge', 'Kıdem rozeti',      100, 1),
  ('badge_star',   'badge', 'Yıldız rozeti',     250, 2),
  ('name_glow',    'name',  'Parlayan isim',     250, 1),
  ('name_grad',    'name',  'Renk geçişli isim', 350, 2),
  ('name_rainbow', 'name',  'Gökkuşağı isim',    500, 3),
  ('name_fire',    'name',  'Alevli isim',       600, 4),
  ('font_neon',    'font',  'Neon (Monoton)',    200, 1),
  ('font_retro',   'font',  'Retro (Press Start)', 200, 2),
  ('font_hand',    'font',  'El yazısı (Pacifico)', 200, 3),
  ('font_bold',    'font',  'Kalın (Bungee)',    200, 4)
on conflict (id) do update set category = excluded.category, name = excluded.name, price = excluded.price, sort = excluded.sort;

create table if not exists public.doredor_inventory (
  user_id     uuid not null references auth.users (id) on delete cascade,
  item_id     text not null references public.doredor_store_items (id),
  equipped    boolean not null default false,
  acquired_at timestamptz not null default now(),
  primary key (user_id, item_id)
);
alter table public.doredor_inventory enable row level security;
drop policy if exists "doredor: takılı olanlar herkese, hepsi sahibine" on public.doredor_inventory;
create policy "doredor: takılı olanlar herkese, hepsi sahibine" on public.doredor_inventory for select
  using (equipped or user_id = (select auth.uid()));
grant select on public.doredor_inventory to anon, authenticated;

-- ---------- Jeton işlemleri (yalnızca bu fonksiyonlarla) ----------
create or replace function public.doredor_spend(p_user uuid, p_amount integer, p_kind text, p_other uuid, p_ref text)
returns integer language plpgsql security definer set search_path = public as $$
declare left_ integer;
begin
  update doredor_wallets set coins = coins - p_amount, updated_at = now()
   where user_id = p_user and coins >= p_amount returning coins into left_;
  if not found then raise exception 'Yetersiz jeton' using errcode = 'P0001'; end if;
  insert into doredor_coin_tx (user_id, delta, kind, other, ref) values (p_user, -p_amount, p_kind, p_other, p_ref);
  return left_;
end $$;
revoke execute on function public.doredor_spend(uuid, integer, text, uuid, text) from public, anon, authenticated;

create or replace function public.doredor_buy_item(p_item text)
returns integer language plpgsql security definer set search_path = public as $$
declare it doredor_store_items; me uuid := auth.uid(); left_ integer;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  select * into it from doredor_store_items where id = p_item;
  if not found then raise exception 'Urun bulunamadi'; end if;
  if exists (select 1 from doredor_inventory where user_id = me and item_id = p_item) then raise exception 'Bu urun zaten sende' using errcode = 'P0001'; end if;
  left_ := doredor_spend(me, it.price, 'store', null, p_item);
  update doredor_inventory set equipped = false where user_id = me and item_id in (select id from doredor_store_items where category = it.category);
  insert into doredor_inventory (user_id, item_id, equipped) values (me, p_item, true);
  return left_;
end $$;
revoke execute on function public.doredor_buy_item(text) from public, anon;
grant execute on function public.doredor_buy_item(text) to authenticated;

create or replace function public.doredor_equip(p_item text, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); cat text;
begin
  select s.category into cat from doredor_inventory i join doredor_store_items s on s.id = i.item_id where i.user_id = me and i.item_id = p_item;
  if cat is null then raise exception 'Bu urun sende degil'; end if;
  if p_on then
    update doredor_inventory set equipped = false where user_id = me and item_id in (select id from doredor_store_items where category = cat);
  end if;
  update doredor_inventory set equipped = p_on where user_id = me and item_id = p_item;
end $$;
revoke execute on function public.doredor_equip(text, boolean) from public, anon;
grant execute on function public.doredor_equip(text, boolean) to authenticated;

-- Bağış: kullanıcıya (odada ya da şarkı/klip altında) jeton gönderme.
create or replace function public.doredor_donate(p_to uuid, p_amount integer, p_room uuid default null, p_track uuid default null, p_note text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); left_ integer; note text := left(btrim(coalesce(p_note, '')), 140);
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if p_to is null or p_to = me then raise exception 'Kendine jeton gonderemezsin' using errcode = 'P0001'; end if;
  if p_amount is null or p_amount < 1 or p_amount > 100000 then raise exception 'Gecersiz miktar' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_profiles where user_id = p_to) then raise exception 'Kullanici bulunamadi'; end if;
  if exists (select 1 from doredor_blocks where blocker = p_to and blocked = me) then raise exception 'Bu kullaniciya gonderemezsin' using errcode = 'P0001'; end if;
  left_ := doredor_spend(me, p_amount, 'donate_out', p_to, coalesce(p_room::text, p_track::text));
  insert into doredor_wallets (user_id, coins, received) values (p_to, p_amount, p_amount)
    on conflict (user_id) do update set coins = doredor_wallets.coins + p_amount, received = doredor_wallets.received + p_amount, updated_at = now();
  insert into doredor_coin_tx (user_id, delta, kind, other, ref) values (p_to, p_amount, 'donate_in', me, coalesce(p_room::text, p_track::text));
  if p_room is not null and exists (select 1 from doredor_rooms where id = p_room) then
    insert into doredor_room_messages (room_id, user_id, kind, body, amount, to_user) values (p_room, me, 'donate', note, p_amount, p_to);
  end if;
  begin
    perform doredor_notify(p_to, me, 'donate', p_track, null, p_amount::text || ' jeton' || case when note <> '' then ' · ' || note else '' end);
  exception when others then raise warning 'bagis bildirimi atlandi: %', sqlerrm; end;
  return left_;
end $$;
revoke execute on function public.doredor_donate(uuid, integer, uuid, uuid, text) from public, anon;
grant execute on function public.doredor_donate(uuid, integer, uuid, uuid, text) to authenticated;

-- Oda boostu: 24 saat odalar listesinin en üstünde. Premium boost hakkı varsa onu, yoksa 150 jeton kullanır.
create or replace function public.doredor_boost_room(p_room uuid)
returns text language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); sid bigint; how text;
begin
  if not exists (select 1 from doredor_rooms where id = p_room and owner = me) then raise exception 'Yalnizca kendi odani boostlayabilirsin' using errcode = 'P0001'; end if;
  select id into sid from doredor_subs where user_id = me and plan = 'premium' and ends_at > now() and boost_credits > 0 order by ends_at limit 1 for update;
  if sid is not null then
    update doredor_subs set boost_credits = boost_credits - 1 where id = sid; how := 'credit';
  else
    perform doredor_spend(me, 150, 'room_boost', null, p_room::text); how := 'coins';
  end if;
  update doredor_rooms set boosted_until = greatest(now(), coalesce(boosted_until, now())) + interval '24 hours' where id = p_room;
  return how;
end $$;
revoke execute on function public.doredor_boost_room(uuid) from public, anon;
grant execute on function public.doredor_boost_room(uuid) to authenticated;

-- Premium boost hakkıyla şarkıyı 24 saat öne çıkarma.
create or replace function public.doredor_boost_track_credit(p_track uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); sid bigint; base timestamptz;
begin
  if not exists (select 1 from doredor_tracks where id = p_track and user_id = me) then raise exception 'Yalnizca kendi sarkini boostlayabilirsin' using errcode = 'P0001'; end if;
  select id into sid from doredor_subs where user_id = me and plan = 'premium' and ends_at > now() and boost_credits > 0 order by ends_at limit 1 for update;
  if sid is null then raise exception 'Boost hakkin kalmadi' using errcode = 'P0001'; end if;
  update doredor_subs set boost_credits = boost_credits - 1 where id = sid;
  select greatest(now(), coalesce(max(ends_at), now())) into base from doredor_boosts where track_id = p_track and status = 'active';
  insert into doredor_boosts (track_id, user_id, plan, price_try, status, starts_at, ends_at, payment_ref)
    values (p_track, me, 'day', 0, 'active', base, base + interval '1 day', 'premium');
end $$;
revoke execute on function public.doredor_boost_track_credit(uuid) from public, anon;
grant execute on function public.doredor_boost_track_credit(uuid) to authenticated;

-- ---------- Bildirim: bağış türü ----------
alter table public.doredor_notifications drop constraint if exists doredor_notifications_type_check;
alter table public.doredor_notifications add constraint doredor_notifications_type_check
  check (type in ('reply', 'comment', 'comment_like', 'dm', 'follow', 'donate'));
alter table public.doredor_devices alter column types set default array['reply', 'comment', 'comment_like', 'dm', 'follow', 'donate'];
update public.doredor_devices set types = array_append(types, 'donate') where not ('donate' = any (types));

revoke truncate, references, trigger on public.doredor_catalog, public.doredor_wallets, public.doredor_coin_tx, public.doredor_orders,
  public.doredor_subs, public.doredor_rooms, public.doredor_room_messages, public.doredor_store_items, public.doredor_inventory from anon, authenticated;

-- ---------- Gizli mesajlar ----------
-- Gönderen alıcıya hiçbir şekilde gösterilmez: gönderenin kim olduğu ayrı bir tabloda tutulur
-- ve o tabloya istemcilerin hiçbir erişimi yoktur. Gönderme, engelleme ve "gönderdiklerim"
-- yalnızca aşağıdaki fonksiyonlarla yapılır.
create table if not exists public.doredor_anon_msgs (
  id         bigint generated always as identity primary key,
  recipient  uuid not null references auth.users (id) on delete cascade,
  body       text not null check (char_length(btrim(body)) between 1 and 500),
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists doredor_anon_msgs_rcpt on public.doredor_anon_msgs (recipient, id desc);
create table if not exists public.doredor_anon_senders (
  msg_id     bigint primary key references public.doredor_anon_msgs (id) on delete cascade,
  sender     uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists doredor_anon_senders_sender on public.doredor_anon_senders (sender, created_at desc);
create table if not exists public.doredor_anon_blocks (
  recipient  uuid not null references auth.users (id) on delete cascade,
  sender     uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (recipient, sender)
);
alter table public.doredor_anon_msgs enable row level security;
alter table public.doredor_anon_senders enable row level security;   -- politika yok: kimse okuyamaz
alter table public.doredor_anon_blocks enable row level security;    -- politika yok: kimse okuyamaz
drop policy if exists "doredor: alıcı görür" on public.doredor_anon_msgs;
create policy "doredor: alıcı görür" on public.doredor_anon_msgs for select to authenticated using (recipient = (select auth.uid()));
drop policy if exists "doredor: alıcı siler" on public.doredor_anon_msgs;
create policy "doredor: alıcı siler" on public.doredor_anon_msgs for delete to authenticated using (recipient = (select auth.uid()));
drop policy if exists "doredor: alıcı okundu yapar" on public.doredor_anon_msgs;
create policy "doredor: alıcı okundu yapar" on public.doredor_anon_msgs for update to authenticated
  using (recipient = (select auth.uid())) with check (recipient = (select auth.uid()));
revoke all on public.doredor_anon_msgs, public.doredor_anon_senders, public.doredor_anon_blocks from anon, authenticated;
grant select, delete on public.doredor_anon_msgs to authenticated;
grant update (read_at) on public.doredor_anon_msgs to authenticated;

create or replace function public.doredor_anon_send(p_to uuid, p_body text)
returns bigint language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); nid bigint;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if p_to is null or p_to = me then raise exception 'Kendine gizli mesaj gonderemezsin' using errcode = 'P0001'; end if;
  if char_length(b) < 1 or char_length(b) > 500 then raise exception 'Mesaj 1-500 karakter olmali' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_profiles where user_id = me) then raise exception 'Once kullanici adi sec' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_profiles where user_id = p_to) then raise exception 'Kullanici bulunamadi' using errcode = 'P0001'; end if;
  if exists (select 1 from doredor_blocks where blocker = p_to and blocked = me)
     or exists (select 1 from doredor_anon_blocks where recipient = p_to and sender = me) then
    raise exception 'Bu kisiye gizli mesaj gonderemezsin' using errcode = 'P0001';
  end if;
  if exists (select 1 from doredor_anon_senders where sender = me and created_at > now() - interval '5 seconds') then
    raise exception 'Cok hizli gonderiyorsun, biraz bekle' using errcode = 'P0001';
  end if;
  if (select count(*) from doredor_anon_senders s join doredor_anon_msgs m on m.id = s.msg_id where s.sender = me and m.recipient = p_to and s.created_at > now() - interval '1 day') >= 10 then
    raise exception 'Bu kisiye bugun yeterince gizli mesaj gonderdin' using errcode = 'P0001';
  end if;
  insert into doredor_anon_msgs (recipient, body) values (p_to, b) returning id into nid;
  insert into doredor_anon_senders (msg_id, sender) values (nid, me);
  return nid;
end $$;
revoke execute on function public.doredor_anon_send(uuid, text) from public, anon;
grant execute on function public.doredor_anon_send(uuid, text) to authenticated;

-- Gönderen, kendi gönderdiklerini (alıcısıyla) görür.
create or replace function public.doredor_anon_sent()
returns table (id bigint, recipient uuid, body text, read_at timestamptz, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.recipient, m.body, m.read_at, m.created_at
    from doredor_anon_senders s join doredor_anon_msgs m on m.id = s.msg_id
   where s.sender = auth.uid() order by m.id desc limit 100;
$$;
revoke execute on function public.doredor_anon_sent() from public, anon;
grant execute on function public.doredor_anon_sent() to authenticated;

-- Alıcı, kim olduğunu görmeden bir gizli mesajın sahibini engeller (o kişiden gelen tüm gizli mesajlar da silinir).
create or replace function public.doredor_anon_block(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare s uuid;
begin
  select a.sender into s from doredor_anon_senders a join doredor_anon_msgs m on m.id = a.msg_id where a.msg_id = p_id and m.recipient = auth.uid();
  if s is null then raise exception 'Mesaj bulunamadi'; end if;
  insert into doredor_anon_blocks (recipient, sender) values (auth.uid(), s) on conflict do nothing;
  delete from doredor_anon_msgs m using doredor_anon_senders a where a.msg_id = m.id and m.recipient = auth.uid() and a.sender = s;
end $$;
revoke execute on function public.doredor_anon_block(bigint) from public, anon;
grant execute on function public.doredor_anon_block(bigint) to authenticated;

-- Bildirim: "Sana gizli bir mesaj geldi" (gönderen bildirime de yazılmaz).
alter table public.doredor_notifications drop constraint if exists doredor_notifications_type_check;
alter table public.doredor_notifications add constraint doredor_notifications_type_check
  check (type in ('reply', 'comment', 'comment_like', 'dm', 'follow', 'donate', 'anon'));
alter table public.doredor_notifications alter column actor drop not null;
alter table public.doredor_devices alter column types set default array['reply', 'comment', 'comment_like', 'dm', 'follow', 'donate', 'anon'];
update public.doredor_devices set types = array_append(types, 'anon') where not ('anon' = any (types));
create or replace function public.doredor_on_anon_msg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    insert into doredor_notifications (user_id, actor, type, body) values (new.recipient, null, 'anon', null);
  exception when others then raise warning 'gizli mesaj bildirimi atlandi: %', sqlerrm; end;
  return new;
end $$;
drop trigger if exists doredor_anon_msg_notify on public.doredor_anon_msgs;
create trigger doredor_anon_msg_notify after insert on public.doredor_anon_msgs for each row execute function public.doredor_on_anon_msg();
