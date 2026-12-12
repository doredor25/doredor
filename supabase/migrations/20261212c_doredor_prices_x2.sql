-- Mağaza fiyatlarına %100 zam (jetonla satılan her şey)
update public.doredor_store_items set price = price * 2;
create or replace function public.doredor_coin_price(p_item text) returns integer language sql immutable as $$
  select case p_item when 'premium' then 800 when 'room6' then 600 when 'room10' then 1000 when 'roomlock' then 2600
    when 'boost_day' then 400 when 'boost_week' then 2200 when 'boost_month' then 6000 end
$$;
-- Oda boostu 150 → 300 jeton (doredor_boost_room içinde)
