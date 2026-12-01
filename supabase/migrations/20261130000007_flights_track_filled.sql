-- Full flown track is fetched from FlightAware /track once per flight, when first seen airborne.
alter table public.flights add column if not exists track_filled boolean not null default false;
