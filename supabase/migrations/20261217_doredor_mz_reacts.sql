-- Meydan şarkı kartı tepkileri (❤️ 🔥 👏): ayrı mesaj yerine kartta sayı olarak görünür.
create table if not exists doredor_mz_reacts (
  message_id bigint not null references doredor_messages(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  emoji text not null check (emoji in ('❤️','🔥','👏')),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji));
alter table doredor_mz_reacts enable row level security;
drop policy if exists mzr_sel on doredor_mz_reacts;
create policy mzr_sel on doredor_mz_reacts for select to anon, authenticated using (true);
drop policy if exists mzr_ins on doredor_mz_reacts;
create policy mzr_ins on doredor_mz_reacts for insert to authenticated with check (user_id = auth.uid());
drop policy if exists mzr_del on doredor_mz_reacts;
create policy mzr_del on doredor_mz_reacts for delete to authenticated using (user_id = auth.uid());
revoke all on doredor_mz_reacts from anon, authenticated;
grant select on doredor_mz_reacts to anon, authenticated;
grant insert (message_id, emoji) on doredor_mz_reacts to authenticated;
grant delete on doredor_mz_reacts to authenticated;
