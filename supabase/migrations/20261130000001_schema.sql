-- FlightTracker schema: reference data, shared flight cache, per-user tables, RLS.
-- Follows the "FlightTracker — Supabase data models" doc (2026-11-29/30).
-- All times are timestamptz in UTC; local times are formatted in the app from airports.tz.

-- ───────────────────────── Enums ─────────────────────────
create type public.flight_stage as enum
  ('scheduled', 'taxi_out', 'cruise', 'approach', 'landed', 'cancelled', 'diverted');
create type public.position_source as enum ('observed', 'predicted');
create type public.flight_event_kind as enum
  ('gate_assigned', 'gate_changed', 'delay', 'boarding', 'pushback', 'takeoff', 'cruise',
   'descent', 'landed', 'at_gate', 'baggage_belt', 'cancelled', 'diverted');
create type public.friend_status as enum ('pending', 'accepted');
create type public.tracking_role as enum ('passenger', 'watching');
create type public.activity_kind as enum ('countdown', 'live');

-- Keeps updated_at current on tables that have it.
create function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ───────────────────────── Reference data ─────────────────────────
create table public.airlines (
  iata        text primary key check (iata ~ '^[A-Z0-9]{2}$'),
  icao        text unique check (icao ~ '^[A-Z]{3}$'),
  name        text not null,
  brand_color text check (brand_color ~ '^#[0-9A-Fa-f]{6}$'),
  logo_path   text
);

create table public.airports (
  iata         text primary key check (iata ~ '^[A-Z]{3}$'),
  icao         text unique check (icao ~ '^[A-Z]{4}$'),
  name         text not null,
  city         text not null,
  country_code text not null check (country_code ~ '^[A-Z]{2}$'),
  tz           text not null,
  lat          double precision not null,
  lon          double precision not null
);

-- ───────────────────────── Flight cache (shared) ─────────────────────────
create table public.flights (
  id               uuid primary key default gen_random_uuid(),
  fr24_id          text unique,
  fa_flight_id     text unique,
  airline_iata     text not null references public.airlines,
  flight_number    text not null,              -- e.g. PR102
  callsign         text,                       -- e.g. PAL102
  service_date     date not null,              -- scheduled departure date, origin local zone
  origin_iata      text not null references public.airports,
  dest_iata        text not null references public.airports,
  diverted_iata    text references public.airports,
  sched_dep        timestamptz,
  sched_arr        timestamptz,
  est_dep          timestamptz,
  est_arr          timestamptz,
  actual_off_block timestamptz,
  actual_takeoff   timestamptz,
  actual_landing   timestamptz,
  actual_on_block  timestamptz,
  stage            public.flight_stage not null default 'scheduled',
  dep_terminal     text,
  dep_gate         text,
  arr_terminal     text,
  arr_gate         text,
  baggage_belt     text,
  aircraft_type    text,
  aircraft_reg     text,
  last_position_at timestamptz,
  last_synced_at   timestamptz,
  next_sync_at     timestamptz not null default now(),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (flight_number, service_date)
);
create trigger flights_touch before update on public.flights
  for each row execute function public.touch_updated_at();

create table public.flight_positions (
  id                 bigint generated always as identity primary key,
  flight_id          uuid not null references public.flights on delete cascade,
  recorded_at        timestamptz not null,
  lat                double precision not null,
  lon                double precision not null,
  altitude_ft        integer,
  ground_speed_kt    smallint,
  track_deg          smallint,
  vertical_speed_fpm smallint,
  source             public.position_source not null default 'observed'
);

create table public.flight_events (
  id            bigint generated always as identity primary key,
  flight_id     uuid not null references public.flights on delete cascade,
  kind          public.flight_event_kind not null,
  occurred_at   timestamptz not null,
  old_value     text,
  new_value     text,
  delay_minutes integer,
  created_at    timestamptz not null default now()
);

-- ───────────────────────── Per-user tables ─────────────────────────
create table public.profiles (
  id                uuid primary key references auth.users on delete cascade,
  username          text unique check (username ~ '^[a-z0-9_.]{3,24}$'),
  display_name      text,
  avatar_path       text,
  home_airport_iata text references public.airports,
  created_at        timestamptz not null default now()
);

create table public.friendships (
  user_a       uuid not null references public.profiles on delete cascade,
  user_b       uuid not null references public.profiles on delete cascade,
  requested_by uuid not null,
  status       public.friend_status not null default 'pending',
  created_at   timestamptz not null default now(),
  accepted_at  timestamptz,
  primary key (user_a, user_b),
  check (user_a < user_b),
  check (requested_by in (user_a, user_b))
);

create table public.friend_alerts (
  user_id    uuid not null references public.profiles on delete cascade,
  friend_id  uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, friend_id),
  check (user_id <> friend_id)
);

create table public.tracked_flights (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles on delete cascade,
  flight_id   uuid not null references public.flights on delete cascade,
  role        public.tracking_role not null default 'passenger',
  seat        text,
  booking_ref text,
  notify      boolean not null default true,   -- own flights: alerts on by default
  created_at  timestamptz not null default now(),
  unique (user_id, flight_id)
);

create table public.devices (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null references public.profiles on delete cascade,
  apns_token          text not null unique,
  push_to_start_token text,
  environment         text not null default 'production' check (environment in ('sandbox', 'production')),
  app_version         text,
  last_seen_at        timestamptz not null default now()
);

create table public.live_activities (
  id                  uuid primary key default gen_random_uuid(),
  device_id           uuid not null references public.devices on delete cascade,
  tracked_flight_id   uuid not null references public.tracked_flights on delete cascade,
  kind                public.activity_kind not null,
  activity_push_token text not null unique,
  started_at          timestamptz not null default now(),
  ended_at            timestamptz
);

-- ───────────────────────── Indexes ─────────────────────────
create index flight_positions_flight_time on public.flight_positions (flight_id, recorded_at);
create index flight_events_flight_time    on public.flight_events (flight_id, occurred_at);
create index tracked_flights_flight       on public.tracked_flights (flight_id);
create index tracked_flights_user         on public.tracked_flights (user_id);
create index flights_sync_queue           on public.flights (next_sync_at)
  where stage not in ('landed', 'cancelled');
create index flights_sched_dep            on public.flights (sched_dep);
create index friendships_user_b_accepted  on public.friendships (user_b) where status = 'accepted';
create index live_activities_open         on public.live_activities (tracked_flight_id) where ended_at is null;
create index devices_user                 on public.devices (user_id);
create index friend_alerts_friend         on public.friend_alerts (friend_id);

-- ───────────────────────── Profile on sign-up ─────────────────────────
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ───────────────────────── RLS helpers ─────────────────────────
-- Security definer so policies can call them without recursing through RLS.

create function public.is_friend(other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.friendships f
    where f.status = 'accepted'
      and f.user_a = least(auth.uid(), other)
      and f.user_b = greatest(auth.uid(), other)
  );
$$;

-- Active = taxiing, airborne, on approach, or landed/diverted but not yet at the gate.
create function public.flight_is_active(fid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.flights fl
    where fl.id = fid
      and (fl.stage in ('taxi_out', 'cruise', 'approach')
           or (fl.stage in ('landed', 'diverted') and fl.actual_on_block is null))
  );
$$;

-- I track it, or a friend tracks it and it is active.
create function public.can_see_flight(fid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.tracked_flights tf
    where tf.flight_id = fid
      and (tf.user_id = auth.uid()
           or (public.is_friend(tf.user_id) and public.flight_is_active(fid)))
  );
$$;

revoke execute on function public.is_friend(uuid), public.flight_is_active(uuid),
  public.can_see_flight(uuid) from public, anon;
grant execute on function public.is_friend(uuid), public.flight_is_active(uuid),
  public.can_see_flight(uuid) to authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ───────────────────────── Row-level security ─────────────────────────
alter table public.airlines         enable row level security;
alter table public.airports         enable row level security;
alter table public.flights          enable row level security;
alter table public.flight_positions enable row level security;
alter table public.flight_events    enable row level security;
alter table public.profiles         enable row level security;
alter table public.friendships      enable row level security;
alter table public.friend_alerts    enable row level security;
alter table public.tracked_flights  enable row level security;
alter table public.devices          enable row level security;
alter table public.live_activities  enable row level security;

-- Reference data: read by any signed-in user; writes only via service role (bypasses RLS).
create policy airlines_read on public.airlines for select to authenticated using (true);
create policy airports_read on public.airports for select to authenticated using (true);

-- Flight cache: read if visible; written only by Edge Functions with the service role.
create policy flights_read   on public.flights          for select to authenticated using (public.can_see_flight(id));
create policy positions_read on public.flight_positions for select to authenticated using (public.can_see_flight(flight_id));
create policy events_read    on public.flight_events    for select to authenticated using (public.can_see_flight(flight_id));

-- Profiles: anyone signed in can look people up (friend search); you edit your own.
create policy profiles_read   on public.profiles for select to authenticated using (true);
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Friendships.
create policy friendships_read on public.friendships for select to authenticated
  using (auth.uid() in (user_a, user_b));
create policy friendships_request on public.friendships for insert to authenticated
  with check (requested_by = (select auth.uid()) and (select auth.uid()) in (user_a, user_b)
              and status = 'pending' and accepted_at is null);
create policy friendships_accept on public.friendships for update to authenticated
  using (auth.uid() in (user_a, user_b) and (select auth.uid()) <> requested_by and status = 'pending')
  with check (status = 'accepted');
create policy friendships_delete on public.friendships for delete to authenticated
  using (auth.uid() in (user_a, user_b));
-- Only status/accepted_at may change on update.
revoke update on public.friendships from authenticated;
grant update (status, accepted_at) on public.friendships to authenticated;

-- Friend alerts (opt-in; no row = off).
create policy friend_alerts_read on public.friend_alerts for select to authenticated
  using (user_id = (select auth.uid()));
create policy friend_alerts_insert on public.friend_alerts for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_friend(friend_id));
create policy friend_alerts_delete on public.friend_alerts for delete to authenticated
  using (user_id = (select auth.uid()));

-- Tracked flights: own rows only. Friends read the friend_flights view below instead,
-- so seat and booking_ref can never be selected by anyone but the owner.
-- Inserts go through the track-flight Edge Function, but direct inserts of own rows are allowed.
create policy tracked_read   on public.tracked_flights for select to authenticated using (user_id = (select auth.uid()));
create policy tracked_insert on public.tracked_flights for insert to authenticated with check (user_id = (select auth.uid()));
create policy tracked_update on public.tracked_flights for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy tracked_delete on public.tracked_flights for delete to authenticated using (user_id = (select auth.uid()));

-- Devices and Live Activities: own rows only.
create policy devices_all on public.devices for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy live_activities_all on public.live_activities for all to authenticated
  using (exists (select 1 from public.devices d where d.id = device_id and d.user_id = (select auth.uid())))
  with check (
    exists (select 1 from public.devices d where d.id = device_id and d.user_id = (select auth.uid()))
    and exists (select 1 from public.tracked_flights t where t.id = tracked_flight_id and t.user_id = (select auth.uid()))
  );

-- ───────────────────────── Friends' active flights ─────────────────────────
-- Runs with the owner's rights (not security_invoker) so it can read friends' tracked_flights
-- rows, and filters them itself. Private columns (seat, booking_ref) are left out.
create view public.friend_flights as
  select tf.user_id,
         p.username, p.display_name, p.avatar_path,
         tf.flight_id, tf.role,
         f.flight_number, f.airline_iata, f.origin_iata, f.dest_iata, f.diverted_iata,
         f.stage, f.sched_dep, f.sched_arr, f.est_dep, f.est_arr,
         f.actual_takeoff, f.actual_landing, f.last_position_at
  from public.tracked_flights tf
  join public.flights  f on f.id = tf.flight_id
  join public.profiles p on p.id = tf.user_id
  where tf.user_id <> auth.uid()
    and public.is_friend(tf.user_id)
    and public.flight_is_active(tf.flight_id);

revoke all on public.friend_flights from public, anon;
grant select on public.friend_flights to authenticated;

-- ───────────────────────── Realtime ─────────────────────────
-- The live screen subscribes to these, filtered by flight_id; RLS still applies.
alter publication supabase_realtime add table public.flights, public.flight_positions, public.flight_events;
