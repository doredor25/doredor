-- Doredor: anlık telefon bildirimi (Firebase Cloud Messaging).
-- Yeni bildirim oluşunca, sahibinin FCM'e kayıtlı telefonu varsa doredor-push fonksiyonu çağrılır.
-- Yalnızca yeni alan, tablo, fonksiyon ve tetikleyici ekler; mevcut veriye dokunmaz. Tekrar çalıştırmak güvenlidir.

create extension if not exists pg_net with schema extensions;

-- Telefonun Firebase jetonu
alter table public.doredor_devices add column if not exists fcm_token text
  check (fcm_token is null or char_length(fcm_token) <= 4096);

-- Özel ayar: fonksiyon adresi ve çağrıyı doğrulayan gizli değer (kimse API'den okuyamaz).
create table if not exists public.doredor_push_config (
  id     int primary key check (id = 1),
  url    text not null,
  secret text not null
);
alter table public.doredor_push_config enable row level security;
revoke all on public.doredor_push_config from anon, authenticated;
insert into public.doredor_push_config (id, url, secret)
values (1, 'https://kuprruzewqrptrxbfnbs.supabase.co/functions/v1/doredor-push', encode(extensions.gen_random_bytes(24), 'hex'))
on conflict (id) do nothing;

-- Telefon, kendi gizli anahtarıyla Firebase jetonunu kaydeder.
create or replace function public.doredor_device_set_token(p_secret text, p_token text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  update doredor_devices set fcm_token = nullif(left(coalesce(p_token, ''), 4096), ''), last_seen = now()
  where secret_hash = encode(extensions.digest(coalesce(p_secret, ''), 'sha256'), 'hex');
  return found;
end $$;
revoke execute on function public.doredor_device_set_token(text, text) from public;
grant execute on function public.doredor_device_set_token(text, text) to anon, authenticated;

-- Fonksiyonun kullandığı yardımcılar: yalnızca sunucu anahtarıyla (service_role) çağrılabilir.
create or replace function public.doredor_push_targets(p_id bigint)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'secret', (select secret from doredor_push_config where id = 1),
    'n', (select row_to_json(x) from (
            select n.type, n.actor, p.username as actor_name, n.body, n.track_id, t.title as track_title
            from doredor_notifications n
            left join doredor_profiles p on p.user_id = n.actor
            left join doredor_tracks t on t.id = n.track_id
            where n.id = p_id and n.read_at is null) x),
    'devices', (select coalesce(json_agg(json_build_object('id', d.id, 'token', d.fcm_token)), '[]'::json)
                from doredor_devices d join doredor_notifications n on n.user_id = d.user_id
                where n.id = p_id and d.fcm_token is not null and n.type = any (d.types) and d.last_id < p_id));
$$;
create or replace function public.doredor_push_done(p_device uuid, p_id bigint, p_ok boolean, p_drop boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_ok then
    -- Gönderildi: 15 dakikalık yedek kontrol aynı bildirimi bir daha göstermesin.
    update doredor_devices set last_id = greatest(last_id, p_id), last_seen = now() where id = p_device;
  elsif p_drop then
    update doredor_devices set fcm_token = null where id = p_device;
  end if;
end $$;
revoke execute on function public.doredor_push_targets(bigint) from public, anon, authenticated;
revoke execute on function public.doredor_push_done(uuid, bigint, boolean, boolean) from public, anon, authenticated;
grant execute on function public.doredor_push_targets(bigint) to service_role;
grant execute on function public.doredor_push_done(uuid, bigint, boolean, boolean) to service_role;

-- Yeni bildirim → (telefonu FCM'e kayıtlıysa) fonksiyonu arka planda çağır. Hata asla bildirimi engellemez.
create or replace function public.doredor_on_notification_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
declare c record;
begin
  begin
    if exists (select 1 from doredor_devices where user_id = new.user_id and fcm_token is not null) then
      select url, secret into c from doredor_push_config where id = 1;
      if c.url is not null then
        perform net.http_post(
          url := c.url,
          body := jsonb_build_object('id', new.id),
          headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', c.secret),
          timeout_milliseconds := 8000);
      end if;
    end if;
  exception when others then
    raise warning 'doredor anlık bildirim atlandı: %', sqlerrm;
  end;
  return new;
end $$;
revoke execute on function public.doredor_on_notification_push() from public, anon, authenticated;
drop trigger if exists doredor_push_notification on public.doredor_notifications;
create trigger doredor_push_notification after insert on public.doredor_notifications
  for each row execute function public.doredor_on_notification_push();
