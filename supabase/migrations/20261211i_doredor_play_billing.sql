-- Google Play satın almaları. Her satın alma jetonu (purchase token) yalnızca bir kez yüklenir.
create table if not exists public.doredor_play_purchases (
  token      text primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  product    text not null,
  order_id   text,
  ref_id     uuid,
  created_at timestamptz not null default now()
);
alter table public.doredor_play_purchases enable row level security;
revoke all on public.doredor_play_purchases from anon, authenticated;

-- Doğrulanmış bir Play satın almasını tek işlemde yükler. Yalnızca play-billing fonksiyonu (service_role) çağırır.
-- Dönüş: 'ok' (yüklendi), 'dup' (bu jeton bu kullanıcı için zaten yüklenmiş), hata: başka kullanıcının jetonu / geçersiz ürün.
create or replace function public.doredor_play_fulfill(p_token text, p_user uuid, p_product text, p_order text, p_track uuid default null)
returns text language plpgsql security definer set search_path = public as $$
declare prev doredor_play_purchases; o doredor_orders; b doredor_boosts; ref uuid; t doredor_tracks;
begin
  select * into prev from doredor_play_purchases where token = p_token for update;
  if found then
    if prev.user_id <> p_user then raise exception 'Satin alma baska hesaba ait'; end if;
    return 'dup';
  end if;
  if p_product in ('boost_day', 'boost_week', 'boost_month') then
    select * into t from doredor_tracks where id = p_track;
    if not found or t.user_id <> p_user then raise exception 'Yalnizca kendi sarkini boostlayabilirsin'; end if;
    insert into doredor_boosts (track_id, user_id, plan) values (t.id, p_user, substr(p_product, 7)) returning * into b;
    perform doredor_activate_boost(b.id, 'play:' || coalesce(p_order, ''));
    ref := b.id;
  else
    if not exists (select 1 from doredor_catalog where id = p_product) then raise exception 'Gecersiz urun'; end if;
    insert into doredor_orders (user_id, item, price_try) values (p_user, p_product, 0) returning * into o;
    perform doredor_fulfill_order(o.id, 'play:' || coalesce(p_order, ''));
    ref := o.id;
  end if;
  insert into doredor_play_purchases (token, user_id, product, order_id, ref_id) values (p_token, p_user, p_product, p_order, ref);
  return 'ok';
end $$;
revoke execute on function public.doredor_play_fulfill(text, uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.doredor_play_fulfill(text, uuid, text, text, uuid) to service_role;
