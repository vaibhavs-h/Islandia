-- Download counter for the website. Run this once in Supabase: SQL Editor > New query > paste > Run.
--
-- One row per UTC day. Row Level Security is on with no policies, so only the server (using the
-- service role key) can read or write it; the public anon key gets nothing.

create table if not exists public.download_counts (
  day date primary key,
  count bigint not null default 0
);

alter table public.download_counts enable row level security;

-- Adds one to today's count (creating the row on the day's first download).
create or replace function public.increment_download()
returns void
language sql
as $$
  insert into public.download_counts (day, count)
  values ((now() at time zone 'utc')::date, 1)
  on conflict (day) do update set count = public.download_counts.count + 1;
$$;

revoke all on function public.increment_download() from public, anon, authenticated;
grant execute on function public.increment_download() to service_role;
