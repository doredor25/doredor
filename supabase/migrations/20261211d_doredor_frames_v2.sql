-- Çerçeveler v2: desenli, süslemeli (taç, hale, kalp, nota...) ve gerçek alev efektli çerçeveler; fiyata göre sıralı.
insert into public.doredor_store_items (id, category, name, price, sort) values
  ('frame_ocean',     'frame', 'Okyanus halkası',      150,  1),
  ('frame_dots',      'frame', 'Noktalı desen',        200,  2),
  ('frame_stripes',   'frame', 'Şeker çubuğu',         250,  3),
  ('frame_checker',   'frame', 'Damalı retro',         250,  4),
  ('frame_gold',      'frame', 'Altın çerçeve',        300,  5),
  ('frame_neon',      'frame', 'Neon çerçeve',         300,  6),
  ('frame_ice',       'frame', 'Buz kristali',         350,  7),
  ('frame_leaf',      'frame', 'Sarmaşık',             400,  8),
  ('frame_hearts',    'frame', 'Kalpli',               400,  9),
  ('frame_music',     'frame', 'Dans eden nota',       450, 10),
  ('frame_galaxy',    'frame', 'Galaksi halesi',       500, 11),
  ('frame_sakura',    'frame', 'Sakura',               550, 12),
  ('frame_lightning', 'frame', 'Şimşek',               600, 13),
  ('frame_rainbow',   'frame', 'Gökkuşağı',            600, 14),
  ('frame_fire',      'frame', 'Alev çerçeve',         750, 15),
  ('frame_aurora',    'frame', 'Kutup ışıkları',       800, 16),
  ('frame_angel',     'frame', 'Melek halesi',         900, 17),
  ('frame_diamond',   'frame', 'Elmas pırıltısı',     1000, 18),
  ('frame_crown',     'frame', 'Kraliyet tacı',       1200, 19)
on conflict (id) do update set category = excluded.category, name = excluded.name, price = excluded.price, sort = excluded.sort;
