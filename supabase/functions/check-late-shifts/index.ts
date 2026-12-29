import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { createServiceClient } from "../_shared/supabase.ts";

// Intended to be invoked on a 5-10 minute schedule (Supabase Cron or external scheduler)
// with header `x-cron-secret: <CRON_SECRET>`.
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

    // 1. Expire unanswered pings older than 60 seconds
    const { data: expiredCount } = await admin.rpc("expire_stale_pings");

    // 2. Detect late scheduled shifts past each team's late_threshold_min
    const { data: teams } = await admin
      .from("teams")
      .select("id, late_threshold_min");

    let lateFlagged = 0;
    const now = new Date();

    for (const team of teams ?? []) {
      const cutoff = new Date(
        now.getTime() - team.late_threshold_min * 60_000,
      ).toISOString();

      const { data: lateShifts } = await admin
        .from("shifts")
        .select("id, staff_id, planned_start, profiles!inner(name)")
        .eq("team_id", team.id)
        .eq("status", "scheduled")
        .is("late_notified_at", null)
        .lte("planned_start", cutoff);

      for (const shift of lateShifts ?? []) {
        const plannedStart = new Date(shift.planned_start);
        const lateMinutes = Math.max(
          team.late_threshold_min,
          Math.floor((now.getTime() - plannedStart.getTime()) / 60_000),
        );
        const staffName = (shift.profiles as unknown as { name: string }).name;

        await admin
          .from("shifts")
          .update({
            is_late: true,
            late_minutes: lateMinutes,
            late_notified_at: now.toISOString(),
          })
          .eq("id", shift.id);

        await admin.rpc("_notify_team_managers", {
          p_team_id: team.id,
          p_type: "late_checkin",
          p_title: `Late check-in: ${staffName}`,
          p_body: `${staffName} has not checked in at HQ (${lateMinutes} min past shift start).`,
          p_data: { shift_id: shift.id, staff_id: shift.staff_id, late_minutes: lateMinutes },
        });

        lateFlagged++;
      }
    }

    return jsonResponse({
      expired_pings: expiredCount ?? 0,
      late_shifts_flagged: lateFlagged,
      checked_at: now.toISOString(),
    });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
