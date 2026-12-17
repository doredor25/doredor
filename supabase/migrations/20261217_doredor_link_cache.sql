-- Bağlantı önizlemesi önbelleği; yalnızca doredor-link-preview fonksiyonu (service role) okur ve yazar.
create table if not exists doredor_link_cache (
  h text primary key,
  url text not null,
  data jsonb,
  ok boolean not null default false,
  fetched_at timestamptz not null default now());
alter table doredor_link_cache enable row level security;
revoke all on doredor_link_cache from anon, authenticated;
