-- Oda isimleri için ücretli efektler (mağaza kategorisi: rname)
alter table public.doredor_store_items drop constraint doredor_store_items_category_check;
alter table public.doredor_store_items add constraint doredor_store_items_category_check check (category = any (array['frame','msg','badge','name','font','room','rfont','layout','rname']));
insert into public.doredor_store_items (id, category, name, price, data, sort) values
 ('rname_gold','rname','Altın parıltı',300,'{}',1),
 ('rname_neon','rname','Neon tabela',350,'{}',2),
 ('rname_ice','rname','Buz kristali',400,'{}',3),
 ('rname_fire','rname','Alevli isim',500,'{}',4),
 ('rname_rainbow','rname','Gökkuşağı akışı',600,'{}',5),
 ('rname_glitch','rname','Glitch',700,'{}',6),
 ('rname_galaxy','rname','Yıldız tozu',900,'{}',7),
 ('rname_royal','rname','Kraliyet',1200,'{}',8)
on conflict (id) do nothing;
