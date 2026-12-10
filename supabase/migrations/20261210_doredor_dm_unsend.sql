-- Mesaj geri alınınca karşı tarafın bildirim listesindeki "sana mesaj gönderdi" kaydı da silinir.
create or replace function public.doredor_on_dm_delete()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  delete from doredor_notifications
   where id = (
     select n.id from doredor_notifications n
      where n.user_id = old.recipient and n.actor = old.sender and n.type = 'dm'
        and n.body is not distinct from left(old.body, 140)
        and n.created_at between old.created_at - interval '10 seconds' and old.created_at + interval '1 minute'
      order by n.created_at
      limit 1);
  return old;
exception when others then
  raise warning 'doredor bildirim silme atlandı: %', sqlerrm;
  return old;
end $$;

revoke execute on function public.doredor_on_dm_delete() from public, anon, authenticated;

drop trigger if exists doredor_dm_deleted on public.doredor_dms;
create trigger doredor_dm_deleted
  after delete on public.doredor_dms
  for each row execute function public.doredor_on_dm_delete();
