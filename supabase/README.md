# Flightmates backend (Supabase)

Project: `dcuhqpszcmdjvzvhjnii` (Singapore). Flight data: FlightAware AeroAPI (Personal tier).

## Layout
- `migrations/` — schema, RLS, seed data, cron, grants, API spend metering. Applied in order.
- `functions/track-flight` — app calls this (user JWT) to add a flight; looks it up on FlightAware.
- `functions/sync-flights` — pg_cron calls it every minute; polls FlightAware by flight stage,
  writes positions, stage changes and timeline events. Stops at the monthly cap.
- `functions/_shared/logic.ts` — pure stage/cadence logic.

## Secrets (Edge Functions)
- `AEROAPI_KEY` (required)
- `AEROAPI_MONTHLY_CAP` (optional, default 4.50 USD)
- `AEROAPI_COST_FLIGHTS`, `AEROAPI_COST_POSITION` (optional per-call estimates)

## Notes
- This project does not auto-grant table privileges to API roles; new tables need explicit GRANTs.
- Friends read `friend_flights` (no seat/booking ref); they can't select `tracked_flights` directly.
