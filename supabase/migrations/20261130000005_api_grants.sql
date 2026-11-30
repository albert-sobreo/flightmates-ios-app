-- This project doesn't auto-grant table privileges to API roles, so grant them explicitly.
-- RLS policies still decide which rows each role sees.
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

grant select on public.airlines, public.airports,
                public.flights, public.flight_positions, public.flight_events,
                public.profiles to authenticated;
grant update (username, display_name, avatar_path, home_airport_iata) on public.profiles to authenticated;
grant select, insert, delete on public.friendships to authenticated;
grant update (status, accepted_at) on public.friendships to authenticated;
grant select, insert, delete on public.friend_alerts to authenticated;
grant select, insert, update, delete on public.tracked_flights, public.devices, public.live_activities to authenticated;
grant select on public.friend_flights to authenticated;
