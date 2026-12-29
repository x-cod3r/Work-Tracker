import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { createServiceClient } from "../_shared/supabase.ts";

// Daily scheduled job to enforce per-team raw location retention (default 90 days)
// and keep the Supabase Free 500 MB database well within limits.
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const expectedSecret = Deno.env.get("CRON_SECRET");
  if (expectedSecret && req.headers.get("x-cron-secret") !== expectedSecret) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  try {
    const admin = createServiceClient();
    const { data: teams, error } = await admin
      .from("teams")
      .select("id, location_retention_days");

    if (error) {
      return jsonResponse({ error: error.message }, 500);
    }

    const summary: Array<Record<string, unknown>> = [];

    for (const team of teams ?? []) {
      const days = team.location_retention_days ?? 90;
      const cutoff = new Date(Date.now() - days * 86_400_000).toISOString();

      const { count: deletedPoints } = await admin
        .from("location_points")
        .delete({ count: "exact" })
        .eq("team_id", team.id)
        .lt("recorded_at", cutoff);

      const { count: deletedGeo } = await admin
        .from("geofence_events")
        .delete({ count: "exact" })
        .eq("team_id", team.id)
        .lt("recorded_at", cutoff);

      summary.push({
        team_id: team.id,
        retention_days: days,
        deleted_location_points: deletedPoints ?? 0,
        deleted_geofence_events: deletedGeo ?? 0,
      });
    }

    return jsonResponse({ pruned: summary });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
