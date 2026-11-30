-- Metered external API calls, so the sync stops before the free monthly credit runs out.
create table public.api_usage (
  api        text not null,
  month      date not null,               -- first day of the month (UTC)
  calls      integer not null default 0,
  est_cost   numeric(10,4) not null default 0,
  updated_at timestamptz not null default now(),
  primary key (api, month)
);
alter table public.api_usage enable row level security;   -- no policies: service role only
grant select, insert, update, delete on public.api_usage to service_role;

-- Atomically records one call. Returns false (and records nothing) if it would pass the cap.
create function public.record_api_call(p_api text, p_cost numeric, p_cap numeric) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  m date := date_trunc('month', now() at time zone 'utc')::date;
  spent numeric;
begin
  insert into public.api_usage (api, month) values (p_api, m) on conflict do nothing;
  select est_cost into spent from public.api_usage where api = p_api and month = m for update;
  if spent + p_cost > p_cap then
    return false;
  end if;
  update public.api_usage
     set calls = calls + 1, est_cost = est_cost + p_cost, updated_at = now()
   where api = p_api and month = m;
  return true;
end $$;
revoke execute on function public.record_api_call(text, numeric, numeric) from public, anon, authenticated;
grant execute on function public.record_api_call(text, numeric, numeric) to service_role;
