-- Doredor: şarkı sözleri. Şarkılara isteğe bağlı bir "sözler" alanı ekler; yalnızca şarkının sahibi düzenleyebilir.
-- Mevcut şarkılara dokunmaz (alan boş başlar). Tekrar çalıştırmak güvenlidir.
alter table public.doredor_tracks add column if not exists lyrics text
  check (lyrics is null or char_length(lyrics) <= 6000);
grant select (lyrics) on public.doredor_tracks to anon, authenticated;
grant insert (lyrics), update (lyrics) on public.doredor_tracks to authenticated;
drop policy if exists "doredor: sahibi sozleri gunceller" on public.doredor_tracks;
create policy "doredor: sahibi sozleri gunceller" on public.doredor_tracks
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
