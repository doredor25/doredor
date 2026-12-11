-- Klip + şarkı: klip kaydı, aynı yüklemede oluşturulan tam şarkıya bağlanır.
alter table public.doredor_tracks add column if not exists song_id uuid references public.doredor_tracks (id) on delete set null;
create index if not exists doredor_tracks_song on public.doredor_tracks (song_id) where song_id is not null;

-- Bağlanan şarkı aynı kullanıcının bir şarkısı olmalı; değilse bağ yok sayılır.
create or replace function public.doredor_track_song_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.song_id is not null and (new.kind <> 'video' or not exists (
      select 1 from doredor_tracks s where s.id = new.song_id and s.user_id = new.user_id and s.kind = 'audio')) then
    new.song_id := null;
  end if;
  return new;
end $$;
drop trigger if exists doredor_track_song_guard on public.doredor_tracks;
create trigger doredor_track_song_guard before insert or update of song_id on public.doredor_tracks
  for each row execute function public.doredor_track_song_guard();

-- Sıkılaştırma: istemci yalnızca içerik alanlarını yazabilir; beğeni/dinlenme/yorum sayaçlarını ekleme sırasında veremez.
revoke insert, truncate, references, trigger on public.doredor_tracks from anon, authenticated;
grant insert (id, user_id, title, artist, genre, kind, media_path, cover_path, sd_path, lyrics, song_id) on public.doredor_tracks to authenticated;
