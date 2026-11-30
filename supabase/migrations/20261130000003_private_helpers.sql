-- Move RLS helpers out of the API-exposed schema (Supabase advisor 0029), and back
-- friend_flights with a private security definer function so the view can be
-- security_invoker (advisor 0010). Same behaviour, nothing callable via /rpc.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

alter function public.is_friend(uuid)        set schema private;
alter function public.flight_is_active(uuid) set schema private;
alter function public.can_see_flight(uuid)   set schema private;
alter function public.handle_new_user()      set schema private;

create or replace function private.can_see_flight(fid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.tracked_flights tf
    where tf.flight_id = fid
      and (tf.user_id = auth.uid()
           or (private.is_friend(tf.user_id) and private.flight_is_active(fid)))
  );
$$;

drop view public.friend_flights;

create function private.friend_flight_rows()
returns table (
  user_id uuid, username text, display_name text, avatar_path text,
  flight_id uuid, role public.tracking_role,
  flight_number text, airline_iata text, origin_iata text, dest_iata text, diverted_iata text,
  stage public.flight_stage, sched_dep timestamptz, sched_arr timestamptz,
  est_dep timestamptz, est_arr timestamptz,
  actual_takeoff timestamptz, actual_landing timestamptz, last_position_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select tf.user_id, p.username, p.display_name, p.avatar_path,
         tf.flight_id, tf.role,
         f.flight_number, f.airline_iata, f.origin_iata, f.dest_iata, f.diverted_iata,
         f.stage, f.sched_dep, f.sched_arr, f.est_dep, f.est_arr,
         f.actual_takeoff, f.actual_landing, f.last_position_at
  from public.tracked_flights tf
  join public.flights  f on f.id = tf.flight_id
  join public.profiles p on p.id = tf.user_id
  where tf.user_id <> auth.uid()
    and private.is_friend(tf.user_id)
    and private.flight_is_active(tf.flight_id);
$$;
revoke execute on function private.friend_flight_rows() from public, anon;
grant execute on function private.friend_flight_rows() to authenticated;

create view public.friend_flights with (security_invoker = true) as
  select * from private.friend_flight_rows();
revoke all on public.friend_flights from public, anon;
grant select on public.friend_flights to authenticated;
