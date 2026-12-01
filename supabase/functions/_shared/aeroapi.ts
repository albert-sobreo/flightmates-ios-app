// Minimal FlightAware AeroAPI v4 client (Personal tier).
// Secret: AEROAPI_KEY. Every call is metered in public.api_usage so we can stop
// before the monthly free credit runs out (AEROAPI_MONTHLY_CAP, default $4.50).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.45.4";

const BASE = "https://aeroapi.flightaware.com/aeroapi";

// Estimated cost per result set (USD). Override with secrets once the portal shows real prices.
const COST = {
  flights: Number(Deno.env.get("AEROAPI_COST_FLIGHTS") ?? "0.005"),
  position: Number(Deno.env.get("AEROAPI_COST_POSITION") ?? "0.01"),
  track: Number(Deno.env.get("AEROAPI_COST_TRACK") ?? "0.012"),
};
const CAP = Number(Deno.env.get("AEROAPI_MONTHLY_CAP") ?? "4.50");

export interface AeroAirport {
  code: string | null; code_icao: string | null; code_iata: string | null; timezone: string | null;
}

export interface AeroFlight {
  ident: string;
  ident_icao: string | null;
  ident_iata: string | null;
  fa_flight_id: string;
  operator_iata: string | null;
  flight_number: string | null;
  registration: string | null;
  aircraft_type: string | null;
  origin: AeroAirport | null;
  destination: AeroAirport | null;
  scheduled_out: string | null; estimated_out: string | null; actual_out: string | null;
  scheduled_off: string | null; estimated_off: string | null; actual_off: string | null;
  scheduled_on: string | null; estimated_on: string | null; actual_on: string | null;
  scheduled_in: string | null; estimated_in: string | null; actual_in: string | null;
  departure_delay: number | null;   // seconds
  arrival_delay: number | null;     // seconds
  terminal_origin: string | null; gate_origin: string | null;
  terminal_destination: string | null; gate_destination: string | null;
  baggage_claim: string | null;
  cancelled: boolean; diverted: boolean;
  status: string | null;
  progress_percent: number | null;
}

export interface AeroPosition {
  latitude: number; longitude: number;
  altitude: number;          // hundreds of feet
  altitude_change: string;   // C climbing, D descending, - level
  groundspeed: number;       // knots
  heading: number | null;
  timestamp: string;
  update_type: string | null; // P = projected (FlightAware's own estimate), A/M/Z/O/D/X observed
}

export interface AeroFlightPosition {
  fa_flight_id: string;
  actual_off: string | null;
  actual_on: string | null;
  last_position: AeroPosition | null;
}

export class BudgetExceeded extends Error {}

async function meter(db: SupabaseClient, kind: keyof typeof COST) {
  const { data, error } = await db.rpc("record_api_call", { p_api: "aeroapi", p_cost: COST[kind], p_cap: CAP });
  if (error) throw error;
  if (data !== true) throw new BudgetExceeded(`AeroAPI monthly cap of $${CAP} reached`);
}

async function get<T>(db: SupabaseClient, kind: keyof typeof COST, path: string, params: Record<string, string> = {}): Promise<T> {
  const key = Deno.env.get("AEROAPI_KEY");
  if (!key) throw new Error("AEROAPI_KEY secret is not set");
  await meter(db, kind);
  const url = new URL(BASE + path);
  for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
  const res = await fetch(url, { headers: { "x-apikey": key, Accept: "application/json" } });
  if (!res.ok) throw new Error(`AeroAPI ${path} ${res.status}: ${(await res.text()).slice(0, 300)}`);
  return await res.json() as T;
}

/** Flights for an ident (e.g. 5J5054 or CEB5054) departing in [start, end). One result set. */
// AeroAPI only knows flights from about 10 days ago to 2 days ahead; we clamp to that window
// and skip the call (no charge) when the flight is further out.
export async function flightsByIdent(db: SupabaseClient, ident: string, startISO: string, endISO: string) {
  const now = Date.now();
  const start = Math.max(Date.parse(startISO), now - 9 * 86400_000);
  const end = Math.min(Date.parse(endISO), now + 47 * 3600_000);
  if (start >= end) return [] as AeroFlight[];
  startISO = new Date(start).toISOString();
  endISO = new Date(end).toISOString();
  const body = await get<{ flights: AeroFlight[] }>(db, "flights", `/flights/${encodeURIComponent(ident)}`, {
    start: startISO.slice(0, 19) + "Z", end: endISO.slice(0, 19) + "Z", max_pages: "1",
  });
  return body.flights ?? [];
}

/**
 * FlightAware's own ident is the ICAO one (CEB5039); try that first, then the IATA one (5J5039).
 */
export async function findLegs(db: SupabaseClient, icaoIdent: string | null, iataIdent: string, startISO: string, endISO: string) {
  if (icaoIdent) {
    const legs = await flightsByIdent(db, icaoIdent, startISO, endISO);
    if (legs.length) return legs;
  }
  return flightsByIdent(db, iataIdent, startISO, endISO);
}

/** Latest position (plus actual off/on) for a specific flight. */
export function flightPosition(db: SupabaseClient, faFlightId: string) {
  return get<AeroFlightPosition>(db, "position", `/flights/${encodeURIComponent(faFlightId)}/position`);
}

/** Every position FlightAware has for a flight so far, oldest first. */
export async function flightTrack(db: SupabaseClient, faFlightId: string) {
  const body = await get<{ positions: AeroPosition[] }>(db, "track", `/flights/${encodeURIComponent(faFlightId)}/track`);
  return body.positions ?? [];
}

/** Pick the flight leg that matches our row (origin, else the closest scheduled departure). */
export function pickLeg(flights: AeroFlight[], originIata: string | null, targetDepISO: string | null) {
  const legs = flights.filter((f) => !originIata || f.origin?.code_iata === originIata);
  const pool = legs.length ? legs : flights;
  if (!targetDepISO) return pool[0] ?? null;
  const t = Date.parse(targetDepISO);
  return pool.slice().sort((a, b) =>
    Math.abs(Date.parse(a.scheduled_out ?? a.scheduled_off ?? "") - t) -
    Math.abs(Date.parse(b.scheduled_out ?? b.scheduled_off ?? "") - t))[0] ?? null;
}
