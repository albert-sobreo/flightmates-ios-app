// Pure flight-state logic used by sync-flights (FlightAware AeroAPI). No I/O, unit tested.

export type Stage = "scheduled" | "taxi_out" | "cruise" | "approach" | "landed" | "cancelled" | "diverted";

export interface LatLon { lat: number; lon: number }

export interface FlightRow {
  id: string;
  flight_number: string;
  fa_flight_id: string | null;
  stage: Stage;
  sched_dep: string | null; sched_arr: string | null;
  est_dep: string | null; est_arr: string | null;
  actual_off_block: string | null; actual_takeoff: string | null;
  actual_landing: string | null; actual_on_block: string | null;
  dep_terminal: string | null; dep_gate: string | null;
  arr_terminal: string | null; arr_gate: string | null;
  baggage_belt: string | null;
  last_position_at: string | null;
  origin_iata: string; dest_iata: string;
  origin: LatLon; dest: LatLon;
}

/** The AeroAPI /flights/{ident} fields we use (see aeroapi.ts). */
export interface AeroLike {
  fa_flight_id: string;
  registration: string | null; aircraft_type: string | null;
  origin: { code_iata: string | null } | null; destination: { code_iata: string | null } | null;
  scheduled_out: string | null; estimated_out: string | null; actual_out: string | null;
  scheduled_off: string | null; estimated_off: string | null; actual_off: string | null;
  scheduled_on: string | null; estimated_on: string | null; actual_on: string | null;
  scheduled_in: string | null; estimated_in: string | null; actual_in: string | null;
  departure_delay: number | null; arrival_delay: number | null;
  terminal_origin: string | null; gate_origin: string | null;
  terminal_destination: string | null; gate_destination: string | null;
  baggage_claim: string | null;
  cancelled: boolean; diverted: boolean;
}

export interface Fix {
  lat: number; lon: number; altFt: number; gspeed: number; track: number;
  descending: boolean; timestamp: string; predicted: boolean;
}

export interface EventOut {
  kind: string; occurred_at: string;
  old_value?: string | null; new_value?: string | null; delay_minutes?: number | null;
}

const MIN = 60_000;
const R_KM = 6371;
const rad = (d: number) => (d * Math.PI) / 180;
const deg = (r: number) => (r * 180) / Math.PI;

export function distanceKm(a: LatLon, b: LatLon) {
  const dLat = rad(b.lat - a.lat), dLon = rad(b.lon - a.lon);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLon / 2) ** 2;
  return 2 * R_KM * Math.asin(Math.sqrt(h));
}

export function project(lat: number, lon: number, bearingDeg: number, km: number): LatLon {
  const d = km / R_KM, b = rad(bearingDeg), p1 = rad(lat), l1 = rad(lon);
  const p2 = Math.asin(Math.sin(p1) * Math.cos(d) + Math.cos(p1) * Math.sin(d) * Math.cos(b));
  const l2 = l1 + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(p1), Math.cos(d) - Math.sin(p1) * Math.sin(p2));
  return { lat: deg(p2), lon: ((deg(l2) + 540) % 360) - 180 };
}

const iso = (s: string | null | undefined) => (s ? new Date(s).toISOString() : null);
const airborne = (s: Stage) => s === "cruise" || s === "approach";

/** Stage implied by FlightAware's out/off/on/in times. Airborne is refined by position. */
function stageFromTimes(f: FlightRow, a: AeroLike): Stage {
  if (a.cancelled) return "cancelled";
  if (a.actual_on || a.actual_in) return a.diverted ? "diverted" : "landed";
  if (a.actual_off) return airborne(f.stage) ? f.stage : "cruise";
  if (a.actual_out) return "taxi_out";
  return "scheduled";
}

/** Merge an AeroAPI flight into our row. Returns column updates and timeline events. */
export function applyAero(f: FlightRow, a: AeroLike, nowISO: string): { patch: Record<string, unknown>; events: EventOut[] } {
  const patch: Record<string, unknown> = {
    fa_flight_id: a.fa_flight_id,
    sched_dep: iso(a.scheduled_out ?? a.scheduled_off) ?? f.sched_dep,
    sched_arr: iso(a.scheduled_in ?? a.scheduled_on) ?? f.sched_arr,
    est_dep: iso(a.estimated_out ?? a.estimated_off),
    est_arr: iso(a.estimated_in ?? a.estimated_on),
    dep_terminal: a.terminal_origin, dep_gate: a.gate_origin,
    arr_terminal: a.terminal_destination, arr_gate: a.gate_destination,
    baggage_belt: a.baggage_claim,
  };
  if (a.aircraft_type) patch.aircraft_type = a.aircraft_type;
  if (a.registration) patch.aircraft_reg = a.registration;
  const events: EventOut[] = [];
  const at = (s: string | null) => iso(s) ?? nowISO;

  // Gate and belt changes.
  const gate = (kindNew: string, old: string | null, now: string | null) => {
    if (now && now !== old) events.push({ kind: old ? "gate_changed" : kindNew, occurred_at: nowISO, old_value: old, new_value: now });
  };
  gate("gate_assigned", f.dep_gate, a.gate_origin);
  if (a.baggage_claim && a.baggage_claim !== f.baggage_belt) {
    events.push({ kind: "baggage_belt", occurred_at: nowISO, old_value: f.baggage_belt, new_value: a.baggage_claim });
  }

  // Delay: log when the estimate moves by 5+ minutes.
  const prevEst = f.est_dep ? Date.parse(f.est_dep) : (f.sched_dep ? Date.parse(f.sched_dep) : null);
  const newEst = patch.est_dep ? Date.parse(patch.est_dep as string) : null;
  if (!a.actual_out && prevEst && newEst && Math.abs(newEst - prevEst) >= 5 * MIN && a.departure_delay != null) {
    events.push({ kind: "delay", occurred_at: nowISO, delay_minutes: Math.round(a.departure_delay / 60),
      old_value: new Date(prevEst).toISOString(), new_value: new Date(newEst).toISOString() });
  }

  // Milestones, each once.
  if (a.actual_out && !f.actual_off_block) { patch.actual_off_block = at(a.actual_out); events.push({ kind: "pushback", occurred_at: at(a.actual_out) }); }
  if (a.actual_off && !f.actual_takeoff) { patch.actual_takeoff = at(a.actual_off); events.push({ kind: "takeoff", occurred_at: at(a.actual_off) }); }
  if (a.actual_on && !f.actual_landing) { patch.actual_landing = at(a.actual_on); events.push({ kind: "landed", occurred_at: at(a.actual_on) }); }
  if (a.actual_in && !f.actual_on_block) { patch.actual_on_block = at(a.actual_in); events.push({ kind: "at_gate", occurred_at: at(a.actual_in) }); }

  const stage = stageFromTimes(f, a);
  if (stage !== f.stage) {
    patch.stage = stage;
    if (stage === "cancelled") events.push({ kind: "cancelled", occurred_at: nowISO });
    if (stage === "diverted") events.push({ kind: "diverted", occurred_at: nowISO, new_value: a.destination?.code_iata ?? null });
  }
  if (a.diverted && a.destination?.code_iata && a.destination.code_iata !== f.dest_iata) {
    patch.diverted_iata = a.destination.code_iata;
  }
  return { patch, events };
}

/** While airborne: cruise vs approach from position; plus landing/takeoff times from /position. */
export function applyPosition(
  f: FlightRow, fix: Fix | null, actualOff: string | null, actualOn: string | null,
): { patch: Record<string, unknown>; events: EventOut[] } {
  const patch: Record<string, unknown> = {};
  const events: EventOut[] = [];
  if (actualOff && !f.actual_takeoff) { patch.actual_takeoff = iso(actualOff); events.push({ kind: "takeoff", occurred_at: iso(actualOff)! }); }
  if (actualOn) {
    if (!f.actual_landing) { patch.actual_landing = iso(actualOn); events.push({ kind: "landed", occurred_at: iso(actualOn)! }); }
    if (f.stage !== "landed") patch.stage = "landed";
    return { patch, events };
  }
  if (!fix) return { patch, events };
  if (!fix.predicted) patch.last_position_at = fix.timestamp;
  const near = distanceKm(fix, f.dest) < 200;
  const descending = fix.descending && fix.altFt < 15000 && distanceKm(fix, f.origin) > 100;
  let stage: Stage = near || descending ? "approach" : "cruise";
  if (f.stage === "approach") stage = "approach"; // no flip-back on go-arounds or holds
  if (stage !== f.stage) {
    patch.stage = stage;
    events.push({ kind: stage === "approach" ? "descent" : "cruise", occurred_at: fix.timestamp });
  }
  return { patch, events };
}

/** Ghost point during a coverage gap, extrapolated from the last observed fix. */
export function predict(last: Fix, nowMs: number): Fix {
  const hours = (nowMs - Date.parse(last.timestamp)) / 3_600_000;
  const p = project(last.lat, last.lon, last.track, last.gspeed * 1.852 * hours);
  return { ...last, ...p, timestamp: new Date(nowMs).toISOString(), predicted: true };
}

export type Call = "flights" | "position";

/**
 * Which AeroAPI call this stage needs, and when to poll next. Tuned to stay inside the
 * free $5/month: about 25–40 calls for a short domestic flight.
 */
export function plan(f: FlightRow, nowMs: number): { call: Call; next: string } {
  const at = (ms: number) => new Date(ms).toISOString();
  const stop = { call: "flights" as Call, next: "infinity" };
  if (f.stage === "cancelled" || f.actual_on_block) return stop;
  const dep = Date.parse(f.est_dep ?? f.sched_dep ?? new Date(nowMs).toISOString());

  switch (f.stage) {
    case "scheduled": {
      const until = dep - nowMs;
      if (until > 24 * 60 * MIN) return { call: "flights", next: at(nowMs + 12 * 60 * MIN) };
      if (until > 3 * 60 * MIN) return { call: "flights", next: at(nowMs + 2 * 60 * MIN) };
      if (until > 30 * MIN) return { call: "flights", next: at(nowMs + 20 * MIN) };
      if (until > -6 * 60 * MIN) return { call: "flights", next: at(nowMs + 4 * MIN) };
      if (until > -12 * 60 * MIN) return { call: "flights", next: at(nowMs + 30 * MIN) };
      return stop;
    }
    case "taxi_out":
      return { call: "flights", next: at(nowMs + 3 * MIN) };
    case "cruise":
      return { call: "position", next: at(nowMs + 6 * MIN) };
    case "approach":
      return { call: "position", next: at(nowMs + 2 * MIN) };
    case "landed":
    case "diverted": {
      const landed = f.actual_landing ? Date.parse(f.actual_landing) : nowMs;
      if (nowMs > landed + 90 * MIN) return stop;
      return { call: "flights", next: at(nowMs + 5 * MIN) };
    }
  }
  return { call: "flights", next: at(nowMs + 10 * MIN) };
}
