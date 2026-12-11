-- Kullanıcı kendi hesabını uygulama içinden kalıcı olarak siler (Google Play hesap silme şartı).
-- Profil, şarkı kayıtları, mesajlar, cüzdan vb. auth.users'a bağlı olduğu için birlikte silinir.
create or replace function public.doredor_delete_me()
returns void language plpgsql security definer set search_path = public, auth as $$
declare u uuid := auth.uid();
begin
  if u is null then raise exception 'Giris gerekli'; end if;
  delete from auth.users where id = u;
end $$;
revoke execute on function public.doredor_delete_me() from public, anon;
grant execute on function public.doredor_delete_me() to authenticated;
