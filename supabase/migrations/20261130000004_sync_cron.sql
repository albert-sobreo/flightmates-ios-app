-- Schedule sync-flights every minute via pg_cron + pg_net, authenticated with a random
-- secret generated here and kept in Vault (never leaves the database).
create extension if not exists pg_cron;
create extension if not exists pg_net;

select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'sync_cron_secret',
                           'Shared secret between pg_cron and the sync-flights Edge Function');

-- Only the service role (used by the Edge Function) may check the secret.
create function public.check_cron_secret(s text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from vault.decrypted_secrets
                 where name = 'sync_cron_secret' and decrypted_secret = s);
$$;
revoke execute on function public.check_cron_secret(text) from public, anon, authenticated;
grant execute on function public.check_cron_secret(text) to service_role;

select cron.schedule('sync-flights', '* * * * *', $$
  select net.http_post(
    url     := 'https://dcuhqpszcmdjvzvhjnii.supabase.co/functions/v1/sync-flights',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'sync_cron_secret')),
    body    := '{}'::jsonb,
    timeout_milliseconds := 55000);
$$);

-- Daily at 03:00 UTC: thin positions older than 30 days to one per 5 minutes per flight.
select cron.schedule('thin-positions', '0 3 * * *', $$
  delete from public.flight_positions p
  using (
    select id, row_number() over (
             partition by flight_id, date_trunc('hour', recorded_at),
                          floor(extract(minute from recorded_at) / 5)
             order by recorded_at) as rn
    from public.flight_positions
    where recorded_at < now() - interval '30 days'
  ) d
  where p.id = d.id and d.rn > 1;
$$);
