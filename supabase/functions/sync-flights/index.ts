// POST /functions/v1/sync-flights   (called every minute by pg_cron with x-cron-secret from Vault)
// Polls FlightAware AeroAPI for tracked flights that are due, updates the shared flight cache,
// appends positions and timeline events. Spending is capped in api_usage.
// Push alerts / Live Activity updates come later (they need an Apple Developer account).
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { BudgetExceeded, findLegs, flightPosition, flightTrack, pickLeg } from "../_shared/aeroapi.ts";
import { applyAero, applyPosition, type Fix, type FlightRow, plan, predict } from "../_shared/logic.ts";

const MAX_CALLS = 8;   // per run; AeroAPI Personal allows 10/minute

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: ok } = await db.rpc("check_cron_secret", { s: req.headers.get("x-cron-secret") ?? "" });
  if (ok !== true) return new Response("forbidden", { status: 403 });

  const now = Date.now();
  const nowISO = new Date(now).toISOString();

  const { data: rows, error } = await db.from("flights")
    .select(`id, flight_number, callsign, fa_flight_id, stage, sched_dep, sched_arr, est_dep, est_arr,
             actual_off_block, actual_takeoff, actual_landing, actual_on_block,
             dep_terminal, dep_gate, arr_terminal, arr_gate, baggage_belt, last_position_at, track_filled,
             origin_iata, dest_iata, service_date,
             origin:airports!flights_origin_iata_fkey(lat, lon),
             dest:airports!flights_dest_iata_fkey(lat, lon),
             tracked_flights!inner(id)`)
    .lte("next_sync_at", nowISO)
    .is("actual_on_block", null)
    .neq("stage", "cancelled")
    .order("next_sync_at")
    .limit(MAX_CALLS);
  if (error) return Response.json({ error: error.message }, { status: 500 });

  const results: Record<string, string> = {};
  const errors: string[] = [];

  for (const f of (rows ?? []) as unknown as (FlightRow & { service_date: string })[]) {
    const step = plan(f, now);
    let patch: Record<string, unknown> = {};
    let events: Record<string, unknown>[] = [];
    try {
      if (step.call === "position" && f.fa_flight_id) {
        const p = await flightPosition(db, f.fa_flight_id);
        const lp = p.last_position;
        const fix: Fix | null = lp ? {
          lat: lp.latitude, lon: lp.longitude, altFt: (lp.altitude ?? 0) * 100, gspeed: lp.groundspeed ?? 0,
          track: lp.heading ?? 0, descending: lp.altitude_change === "D",
          timestamp: new Date(lp.timestamp).toISOString(), predicted: lp.update_type === "P",
        } : null;
        ({ patch, events } = applyPosition(f, fix, p.actual_off, p.actual_on));
        // First time we see it airborne: fetch the whole flown track once, so the app can draw
        // the real path instead of a straight line from the origin. Later points come from
        // the regular position polls.
        const row = f as FlightRow & { track_filled?: boolean };
        if (!row.track_filled && (p.actual_off || fix)) {
          try {
            const { data: first } = await db.from("flight_positions").select("recorded_at").eq("flight_id", f.id)
              .eq("source", "observed").order("recorded_at").limit(1).maybeSingle();
            const before = first ? Date.parse(first.recorded_at) : Infinity;
            const past = (await flightTrack(db, f.fa_flight_id!))
              .filter((q) => q.update_type !== "P" && Date.parse(q.timestamp) < before);
            for (let i = 0; i < past.length; i += 500) {
              const { error: tErr } = await db.from("flight_positions").insert(past.slice(i, i + 500).map((q) => ({
                flight_id: f.id, recorded_at: new Date(q.timestamp).toISOString(), lat: q.latitude, lon: q.longitude,
                altitude_ft: Math.round((q.altitude ?? 0) * 100), ground_speed_kt: Math.round(q.groundspeed ?? 0),
                track_deg: q.heading == null ? null : Math.round(q.heading), source: "observed",
              })));
              if (tErr) throw tErr;
            }
            patch.track_filled = true;
          } catch (e) {
            if (e instanceof BudgetExceeded) throw e;
            errors.push(`${f.flight_number} track: ${e instanceof Error ? e.message : String(e)}`);
          }
        }
        if (fix) {
          const stale = now - Date.parse(fix.timestamp) > 3 * 60_000;
          const point = stale && !p.actual_on ? predict(fix, now) : fix;
          const isNewer = !f.last_position_at || Date.parse(point.timestamp) > Date.parse(f.last_position_at);
          if (isNewer) {
            if (!point.predicted) {
              // Real data is back: drop ghost points from the gap.
              await db.from("flight_positions").delete().eq("flight_id", f.id).eq("source", "predicted");
            }
            await db.from("flight_positions").insert({
              flight_id: f.id, recorded_at: point.timestamp, lat: point.lat, lon: point.lon,
              altitude_ft: Math.round(point.altFt), ground_speed_kt: Math.round(point.gspeed),
              track_deg: Math.round(point.track), source: point.predicted ? "predicted" : "observed",
            });
          }
          results[f.flight_number] = `${patch.stage ?? f.stage} · ${Math.round(fix.altFt)} ft · ${Math.round(fix.gspeed)} kt${point.predicted ? " · predicted" : ""}`;
        } else {
          results[f.flight_number] = `${patch.stage ?? f.stage} · no position`;
        }
      } else {
        // Search a window around the service date (origin local time can be ±14 h from UTC).
        const day = Date.parse(f.service_date + "T00:00:00Z");
        const legs = await findLegs(db, (f as { callsign?: string | null }).callsign ?? null, f.flight_number,
          new Date(day - 14 * 3600_000).toISOString(), new Date(day + 38 * 3600_000).toISOString());
        const a = pickLeg(legs, f.origin_iata, f.sched_dep ?? nowISO);
        if (a) {
          ({ patch, events } = applyAero(f, a, nowISO));
          // FlightAware knows the real route; correct ours if it differs and we know the airports.
          for (const [col, code] of [["origin_iata", a.origin?.code_iata], ["dest_iata", a.diverted ? null : a.destination?.code_iata]] as const) {
            if (code && code !== f[col]) {
              const { data: known } = await db.from("airports").select("iata").eq("iata", code).maybeSingle();
              if (known) patch[col] = code;
            }
          }
          results[f.flight_number] = `${patch.stage ?? f.stage} · gate ${a.gate_origin ?? "-"} · delay ${Math.round((a.departure_delay ?? 0) / 60)} min`;
        } else {
          results[f.flight_number] = `not found (${legs.length} legs)`;
        }
      }
    } catch (e) {
      if (e instanceof BudgetExceeded) {
        results[f.flight_number] = "skipped: monthly cap reached";
        // Keep drawing an estimated position while airborne.
        if ((f.stage === "cruise" || f.stage === "approach") && f.last_position_at) {
          const { data: last } = await db.from("flight_positions").select("*").eq("flight_id", f.id)
            .eq("source", "observed").order("recorded_at", { ascending: false }).limit(1).maybeSingle();
          if (last) {
            const g = predict({ lat: last.lat, lon: last.lon, altFt: last.altitude_ft ?? 0, gspeed: last.ground_speed_kt ?? 0,
              track: last.track_deg ?? 0, descending: false, timestamp: last.recorded_at, predicted: false }, now);
            await db.from("flight_positions").insert({ flight_id: f.id, recorded_at: g.timestamp, lat: g.lat, lon: g.lon,
              altitude_ft: Math.round(g.altFt), ground_speed_kt: Math.round(g.gspeed), track_deg: Math.round(g.track), source: "predicted" });
          }
        }
      } else {
        errors.push(`${f.flight_number}: ${e instanceof Error ? e.message : String(e)}`);
      }
    }

    const merged = { ...f, ...patch } as FlightRow;
    patch.next_sync_at = plan(merged, now).next;
    patch.last_synced_at = nowISO;
    const { error: uErr } = await db.from("flights").update(patch).eq("id", f.id);
    if (uErr) errors.push(`${f.flight_number}: ${uErr.message}`);
    if (events.length) {
      const { error: eErr } = await db.from("flight_events").insert(events.map((e) => ({ flight_id: f.id, ...e })));
      if (eErr) errors.push(`${f.flight_number} events: ${eErr.message}`);
    }
  }

  return Response.json({ checked: rows?.length ?? 0, results, errors });
});
