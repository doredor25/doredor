-- Klipler için 480p yedek kopya: oynatıcı bağlantı hızına göre 1080p ya da bu kopyayı seçer.
-- Kopya yalnızca yükleyenin kendi klasöründe olabilir.
alter table public.doredor_tracks add column if not exists sd_path text
  constraint doredor_tracks_sd_path_check
  check (sd_path is null or (length(sd_path) < 300 and sd_path like user_id::text || '/%-sd.mp4'));
