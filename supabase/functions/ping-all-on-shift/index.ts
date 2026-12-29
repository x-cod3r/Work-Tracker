import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { sendHighPriorityDataPush } from "../_shared/fcm.ts";
import { requireSeniorManager } from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { admin, manager } = await requireSeniorManager(req);

    // Find all currently active shifts in the team
    const { data: activeShifts, error: shiftErr } = await admin
      .from("shifts")
      .select("id, staff_id, profiles!inner(id, name, active, fcm_token, consent_at)")
      .eq("team_id", manager.team_id)
      .in("status", ["checked_in", "on_shift"]);

    if (shiftErr) {
      return jsonResponse({ error: shiftErr.message }, 500);
    }

    const oneMinuteAgo = new Date(Date.now() - 60_000).toISOString();
    const results: Array<Record<string, unknown>> = [];

    for (const row of activeShifts ?? []) {
      const staff = row.profiles as unknown as {
        id: string;
        name: string;
        active: boolean;
        fcm_token: string | null;
        consent_at: string | null;
      };

      if (!staff.active || !staff.consent_at) {
        results.push({ staff_id: staff.id, status: "skipped_no_consent" });
        continue;
      }

      const { data: recent } = await admin
        .from("ping_requests")
        .select("id")
        .eq("staff_id", staff.id)
        .gte("created_at", oneMinuteAgo)
        .limit(1)
        .maybeSingle();

      if (recent) {
        results.push({ staff_id: staff.id, status: "rate_limited" });
        continue;
      }

      const { data: pingRow } = await admin
        .from("ping_requests")
        .insert({
          team_id: manager.team_id,
          staff_id: staff.id,
          requested_by: manager.id,
          status: staff.fcm_token ? "sent" : "no_response",
          error_detail: staff.fcm_token ? null : "No push token",
          answered_at: staff.fcm_token ? null : new Date().toISOString(),
        })
        .select("id, created_at")
        .single();

      if (!pingRow) continue;

      if (staff.fcm_token) {
        const push = await sendHighPriorityDataPush(staff.fcm_token, {
          type: "ping",
          ping_id: pingRow.id,
          shift_id: row.id,
          requested_by: manager.name,
          requested_at: pingRow.created_at,
        });
        results.push({
          staff_id: staff.id,
          ping_id: pingRow.id,
          status: push.ok ? "sent" : "push_failed",
        });
      } else {
        results.push({
          staff_id: staff.id,
          ping_id: pingRow.id,
          status: "no_token",
        });
      }
    }

    await admin.from("audit_log").insert({
      team_id: manager.team_id,
      actor_id: manager.id,
      action: "ping_all_on_shift",
      target_type: "team",
      target_id: manager.team_id,
      details: { total_targeted: results.length, results },
    });

    return jsonResponse({ results });
  } catch (err) {
    if (err instanceof Response) return err;
    return jsonResponse(
      { error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
