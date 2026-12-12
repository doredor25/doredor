-- Gizli mesaj artık ücretli (sadece gönderen öder) ve karanlık bir şablonla gönderilir.
alter table public.doredor_anon_msgs add column if not exists theme text not null default 'night'
  check (theme in ('night','mask','ghost','raven','smoke','eclipse','venom','blood'));
alter table public.doredor_coin_tx drop constraint doredor_coin_tx_kind_check;
alter table public.doredor_coin_tx add constraint doredor_coin_tx_kind_check
  check (kind in ('buy','donate_out','donate_in','store','room_boost','gift','payout','payout_refund','anon'));

create or replace function public.doredor_anon_price(p_theme text) returns integer language sql immutable as $$
  select case p_theme when 'night' then 50 when 'mask' then 50 when 'ghost' then 80 when 'smoke' then 80
    when 'raven' then 120 when 'venom' then 120 when 'eclipse' then 200 when 'blood' then 200 end $$;

drop function if exists public.doredor_anon_send(uuid, text);
create or replace function public.doredor_anon_send(p_to uuid, p_body text, p_theme text default 'night')
returns bigint language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); nid bigint; th text := coalesce(p_theme, 'night'); pr integer := doredor_anon_price(coalesce(p_theme, 'night'));
begin
  if me is null then raise exception 'Giris gerekli'; end if;
  if pr is null then raise exception 'Gecersiz sablon' using errcode = 'P0001'; end if;
  if p_to is null or p_to = me then raise exception 'Kendine gizli mesaj gonderemezsin' using errcode = 'P0001'; end if;
  if char_length(b) < 1 or char_length(b) > 500 then raise exception 'Mesaj 1-500 karakter olmali' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_profiles where user_id = me) then raise exception 'Once kullanici adi sec' using errcode = 'P0001'; end if;
  if not exists (select 1 from doredor_profiles where user_id = p_to) then raise exception 'Kullanici bulunamadi' using errcode = 'P0001'; end if;
  if exists (select 1 from doredor_blocks where blocker = p_to and blocked = me)
     or exists (select 1 from doredor_anon_blocks where recipient = p_to and sender = me) then
    raise exception 'Bu kisiye gizli mesaj gonderemezsin' using errcode = 'P0001';
  end if;
  if exists (select 1 from doredor_anon_senders where sender = me and created_at > now() - interval '5 seconds') then
    raise exception 'Cok hizli gonderiyorsun, biraz bekle' using errcode = 'P0001';
  end if;
  if (select count(*) from doredor_anon_senders s join doredor_anon_msgs m on m.id = s.msg_id where s.sender = me and m.recipient = p_to and s.created_at > now() - interval '1 day') >= 10 then
    raise exception 'Bu kisiye bugun yeterince gizli mesaj gonderdin' using errcode = 'P0001';
  end if;
  insert into doredor_anon_msgs (recipient, body, theme) values (p_to, b, th) returning id into nid;
  insert into doredor_anon_senders (msg_id, sender) values (nid, me);
  perform doredor_spend(me, pr, 'anon', null, nid::text);
  return nid;
end $$;
revoke execute on function public.doredor_anon_send(uuid, text, text) from public, anon;
grant execute on function public.doredor_anon_send(uuid, text, text) to authenticated;

drop function if exists public.doredor_anon_sent();
create or replace function public.doredor_anon_sent()
returns table (id bigint, recipient uuid, body text, created_at timestamptz, read_at timestamptz, theme text)
language sql stable security definer set search_path = public as $$
  select m.id, m.recipient, m.body, m.created_at, m.read_at, m.theme from doredor_anon_senders s join doredor_anon_msgs m on m.id = s.msg_id
   where s.sender = auth.uid() order by m.id desc limit 100
$$;
revoke execute on function public.doredor_anon_sent() from public, anon;
grant execute on function public.doredor_anon_sent() to authenticated;
