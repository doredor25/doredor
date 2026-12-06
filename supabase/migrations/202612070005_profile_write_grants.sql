-- Profil upsert işlemi yalnızca oturum açmış kullanıcının kendi satırında çalışır.
-- RLS policies from 202612070003_security_hardening.sql remain authoritative.
revoke insert, update, delete on public.profiles from anon, public;
grant insert, update, delete on public.profiles to authenticated;
