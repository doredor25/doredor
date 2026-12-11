-- Paketler (Premium, oda paketleri) ve şarkı boostları jetonla da alınabilir. Fiyat: 1 TL ≈ 2 jeton.
create or replace function public.doredor_coin_price(p_item text) returns integer language sql immutable as $$
  select case p_item when 'premium' then 400 when 'room6' then 300 when 'room10' then 500
    when 'boost_day' then 200 when 'boost_week' then 1100 when 'boost_month' then 3000 end
$$;
create or replace function public.doredor_buy_pack(p_item text, p_track uuid default null)
returns integer language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); price integer := doredor_coin_price(p_item); left_ integer; o doredor_orders; b doredor_boosts; t doredor_tracks;
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if price is null then raise exception 'Gecersiz urun' using errcode = 'P0001'; end if;
  if p_item like 'boost_%' then
    select * into t from doredor_tracks where id = p_track;
    if not found or t.user_id <> me then raise exception 'Yalnizca kendi sarkini boostlayabilirsin' using errcode = 'P0001'; end if;
  end if;
  left_ := doredor_spend(me, price, 'store', null, 'pack:' || p_item);
  if p_item like 'boost_%' then
    insert into doredor_boosts (track_id, user_id, plan) values (t.id, me, substr(p_item, 7)) returning * into b;
    perform doredor_activate_boost(b.id, 'coins');
  else
    insert into doredor_orders (user_id, item, price_try) values (me, p_item, 0) returning * into o;
    perform doredor_fulfill_order(o.id, 'coins');
  end if;
  return left_;
end $$;
revoke execute on function public.doredor_buy_pack(text, uuid) from public, anon;
grant execute on function public.doredor_buy_pack(text, uuid) to authenticated;
