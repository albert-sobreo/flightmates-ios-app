// POST /functions/v1/track-flight   (called by the app with the user's JWT)
// Body: { flight_number: "PR102", service_date: "2026-12-05",   // local date at origin
//         origin_iata?: "MNL",            // only needed when the number flies several legs that day
//         dest_iata?, sched_dep?, sched_arr?  // only for flights more than 2 days ahead (manual add)
//         role?: "passenger" | "watching", seat?: string, booking_ref?: string }
// Looks the flight up on FlightAware (route, schedule, terminals), finds or creates the shared
// flights row (service role), then adds the user's tracked_flights row.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { type AeroFlight, BudgetExceeded, findLegs, flightTrack } from "../_shared/aeroapi.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  // Who is calling?
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: auth, error: authErr } = await admin.auth.getUser(jwt);
  if (authErr || !auth?.user) return json({ error: "not signed in" }, 401);
  const userId = auth.user.id;

  let b: Record<string, string | undefined>;
  try { b = await req.json(); } catch { return json({ error: "invalid JSON" }, 400); }

  const flightNumber = (b.flight_number ?? "").toUpperCase().replace(/\s+/g, "");
  const m = flightNumber.match(/^([A-Z0-9]{2})(\d{1,4}[A-Z]?)$/);
  if (!m) return json({ error: "flight_number should look like PR102 or 5J5054" }, 400);
  const airline = m[1];
  const serviceDate = b.service_date ?? "";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(serviceDate)) return json({ error: "service_date must be YYYY-MM-DD" }, 400);
  const wantOrigin = b.origin_iata?.toUpperCase() ?? null;
  const role = b.role === "watching" ? "watching" : "passenger";

  const { data: al } = await admin.from("airlines").select("iata, icao").eq("iata", airline).maybeSingle();
  if (!al) return json({ error: `unknown airline ${airline}` }, 400);

  let { data: flight } = await admin.from("flights").select("id")
    .eq("flight_number", flightNumber).eq("service_date", serviceDate).maybeSingle();

  if (!flight) {
    // Look the flight up on FlightAware: route, schedule, terminals.
    const day = Date.parse(serviceDate + "T00:00:00Z");
    let legs: AeroFlight[] = [];
    try {
      legs = await findLegs(admin, al.icao ? `${al.icao}${m[2]}` : null, flightNumber,
        new Date(day - 14 * 3600_000).toISOString(), new Date(day + 38 * 3600_000).toISOString());
    } catch (e) {
      if (e instanceof BudgetExceeded) return json({ error: "flight lookups are paused until next month" }, 429);
      return json({ error: `FlightAware lookup failed: ${e instanceof Error ? e.message : e}` }, 502);
    }
    console.log(JSON.stringify({ ident: flightNumber, serviceDate, found: legs.map((l) => ({
      ident: l.ident, o: l.origin?.code_iata, d: l.destination?.code_iata, out: l.scheduled_out, off: l.scheduled_off, tz: l.origin?.timezone })) }));
    // Keep legs whose scheduled departure falls on service_date in the origin's local time.
    const onDate = legs.filter((l) => {
      const t = l.scheduled_out ?? l.scheduled_off;
      if (!t) return false;
      const local = new Intl.DateTimeFormat("en-CA", { timeZone: l.origin?.timezone ?? "UTC" }).format(new Date(t));
      return local === serviceDate && (!wantOrigin || l.origin?.code_iata === wantOrigin);
    });
    if (onDate.length > 1 && !wantOrigin) {
      return json({ error: "multiple legs that day; pass origin_iata",
        legs: onDate.map((l) => ({ origin: l.origin?.code_iata, dest: l.destination?.code_iata, sched_dep: l.scheduled_out })) }, 409);
    }
    const leg = onDate[0];
    if (!leg) {
      // FlightAware only lists flights up to 2 days ahead. For later flights the app sends the
      // route and scheduled time; the sync fills in the rest once FlightAware has it.
      const o = wantOrigin, d = b.dest_iata?.toUpperCase();
      if (!o || !d || !b.sched_dep || isNaN(Date.parse(b.sched_dep))) {
        return json({ error: `couldn't find ${flightNumber} on ${serviceDate}; send origin_iata, dest_iata and sched_dep to add it manually`, needs_manual: true,
          nearby: legs.map((l) => ({ origin: l.origin?.code_iata, dest: l.destination?.code_iata, sched_dep: l.scheduled_out ?? l.scheduled_off })) }, 404);
      }
      const { data: aps } = await admin.from("airports").select("iata").in("iata", [o, d]);
      if ((aps ?? []).length !== 2 || o === d) return json({ error: "unknown or identical airports" }, 400);
      const { data: created, error } = await admin.from("flights").upsert({
        airline_iata: airline, flight_number: flightNumber,
        callsign: al.icao ? `${al.icao}${m[2]}` : null,
        service_date: serviceDate, origin_iata: o, dest_iata: d,
        sched_dep: new Date(b.sched_dep).toISOString(),
        sched_arr: b.sched_arr && !isNaN(Date.parse(b.sched_arr)) ? new Date(b.sched_arr).toISOString() : null,
        next_sync_at: new Date().toISOString(),
      }, { onConflict: "flight_number,service_date" }).select("id").single();
      if (error) return json({ error: error.message }, 500);
      flight = created;
    } else {
      const origin = leg.origin?.code_iata, dest = leg.destination?.code_iata;
      const { data: aps } = await admin.from("airports").select("iata").in("iata", [origin ?? "", dest ?? ""]);
      if ((aps ?? []).length !== 2) {
        return json({ error: `airport ${origin} or ${dest} isn't in our list yet` }, 422);
      }
      const iso = (s: string | null) => (s ? new Date(s).toISOString() : null);
      const { data: created, error } = await admin.from("flights").upsert({
        airline_iata: airline,
        flight_number: flightNumber,
        callsign: leg.ident_icao ?? (al.icao ? `${al.icao}${m[2]}` : null),
        fa_flight_id: leg.fa_flight_id,
        service_date: serviceDate,
        origin_iata: origin, dest_iata: dest,
        sched_dep: iso(leg.scheduled_out ?? leg.scheduled_off),
        sched_arr: iso(leg.scheduled_in ?? leg.scheduled_on),
        est_dep: iso(leg.estimated_out ?? leg.estimated_off),
        est_arr: iso(leg.estimated_in ?? leg.estimated_on),
        dep_terminal: leg.terminal_origin, dep_gate: leg.gate_origin,
        arr_terminal: leg.terminal_destination, arr_gate: leg.gate_destination,
        aircraft_type: leg.aircraft_type, aircraft_reg: leg.registration,
        // Start at the right stage so the app shows it live straight away.
        stage: leg.cancelled ? "cancelled"
          : (leg.actual_on || leg.actual_in) ? (leg.diverted ? "diverted" : "landed")
          : leg.actual_off ? "cruise"
          : leg.actual_out ? "taxi_out" : "scheduled",
        actual_off_block: iso(leg.actual_out), actual_takeoff: iso(leg.actual_off),
        actual_landing: iso(leg.actual_on), actual_on_block: iso(leg.actual_in),
        next_sync_at: new Date().toISOString(),
      }, { onConflict: "flight_number,service_date" }).select("id").single();
      if (error) return json({ error: error.message }, 500);
      flight = created;

      // Already in the air: fetch the flown path now, so the plane and its line show up as
      // soon as the flight is added instead of after the next sync.
      if (leg.actual_off && !leg.actual_on && !leg.cancelled) {
        try {
          const past = (await flightTrack(admin, leg.fa_flight_id)).filter((q) => q.update_type !== "P");
          for (let i = 0; i < past.length; i += 500) {
            const { error: pErr } = await admin.from("flight_positions").insert(past.slice(i, i + 500).map((q) => ({
              flight_id: created.id, recorded_at: new Date(q.timestamp).toISOString(), lat: q.latitude, lon: q.longitude,
              altitude_ft: Math.round((q.altitude ?? 0) * 100), ground_speed_kt: Math.round(q.groundspeed ?? 0),
              track_deg: q.heading == null ? null : Math.round(q.heading), source: "observed",
            })));
            if (pErr) throw pErr;
          }
          const last = past[past.length - 1];
          await admin.from("flights").update({
            track_filled: true, ...(last ? { last_position_at: new Date(last.timestamp).toISOString() } : {}),
          }).eq("id", created.id);
        } catch (e) {
          // Not fatal: the sync fetches the path on its next run.
          console.log(`track backfill failed for ${flightNumber}: ${e instanceof Error ? e.message : e}`);
        }
      }
    }
  }

  const { data: tracked, error: tErr } = await admin.from("tracked_flights").upsert({
    user_id: userId,
    flight_id: flight!.id,
    role,
    seat: b.seat ?? null,
    booking_ref: b.booking_ref ?? null,
  }, { onConflict: "user_id,flight_id" }).select("id, flight_id").single();
  if (tErr) return json({ error: tErr.message }, 500);

  return json({ tracked_flight_id: tracked.id, flight_id: tracked.flight_id });
});
