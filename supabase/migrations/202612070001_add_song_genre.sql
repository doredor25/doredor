-- Doredor: mandatory song genre support
alter table public.songs
  add column if not exists genre text not null default 'Diğer';

alter table public.songs
  alter column genre set default 'Diğer';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'songs_genre_allowed'
      and conrelid = 'public.songs'::regclass
  ) then
    alter table public.songs
      add constraint songs_genre_allowed
      check (genre in (
        'Pop',
        'Rap / Hip-hop',
        'Elektronik',
        'Rock',
        'Metal',
        'R&B / Soul',
        'Türkçe müzik',
        'Arabesk',
        'Akustik / Folk',
        'Jazz / Blues',
        'Klasik',
        'Indie / Alternatif',
        'Ambient',
        'Diğer'
      ));
  end if;
end $$;
