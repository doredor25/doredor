-- Oda düzenleri (mağazadan satın alınır; standart düzen Neon Kulüp, ücretsiz ve herkeste).
alter table public.doredor_store_items drop constraint if exists doredor_store_items_category_check;
alter table public.doredor_store_items add constraint doredor_store_items_category_check
  check (category in ('frame', 'msg', 'badge', 'name', 'font', 'room', 'rfont', 'layout'));
insert into public.doredor_store_items (id, category, name, price, sort) values
  ('lay_wave',   'layout', 'Okyanus Dalga düzeni',  600, 1),
  ('lay_camp',   'layout', 'Kamp Ateşi düzeni',     800, 2),
  ('lay_galaxy', 'layout', 'Galaksi Yayın düzeni', 1000, 3)
on conflict (id) do update set category = excluded.category, name = excluded.name, price = excluded.price, sort = excluded.sort;
