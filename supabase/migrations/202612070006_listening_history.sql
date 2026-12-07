-- Doredor listening history
-- One row per user/song. Replaying a song updates played_at via client upsert.
create table if not exists public.listening_history (
  user_id uuid not null references auth.users(id) on delete cascade,
  song_id text not null,
  played_at timestamptz not null default now(),
  primary key (user_id, song_id)
);

create index if not exists listening_history_user_played_idx
  on public.listening_history (user_id, played_at desc);

alter table public.listening_history enable row level security;

drop policy if exists "listening_history_select_own" on public.listening_history;
create policy "listening_history_select_own"
  on public.listening_history for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "listening_history_insert_own" on public.listening_history;
create policy "listening_history_insert_own"
  on public.listening_history for insert to authenticated
  with check (user_id = auth.uid());

drop policy if exists "listening_history_update_own" on public.listening_history;
create policy "listening_history_update_own"
  on public.listening_history for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update on public.listening_history to authenticated;
