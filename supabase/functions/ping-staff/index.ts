import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { sendHighPriorityDataPush } from "../_shared/fcm.ts";
import { requireSeniorManager } from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { admin, manager } = await requireSeniorManager(req);
    const { staff_id } = await req.json();
    if (!staff_id) {
      return jsonResponse({ error: "staff_id is required" }, 400);
    }

    // 1. Validate staff belongs to manager's team and has recorded consent
    const { data: staff, error: staffErr } = await admin
      .from("profiles")
      .select("id, team_id, name, active, fcm_token, consent_at")
      .eq("id", staff_id)
      .eq("team_id", manager.team_id)
      .single();

    if (staffErr || !staff || !staff.active) {
      return jsonResponse({ error: "Active staff member not found" }, 404);
    }

    if (!staff.consent_at) {
      return jsonResponse(
        { error: "Staff member has not accepted location consent" },
        403,
      );
    }

    // 2. Enforce active-shift privacy boundary
    const { data: activeShift } = await admin
      .from("shifts")
      .select("id, status")
      .eq("staff_id", staff.id)
      .in("status", ["checked_in", "on_shift"])
      .order("planned_start", { ascending: false })
      .limit(1)
      .maybeSingle();

    if (!activeShift) {
      return jsonResponse(
        { error: "Staff member is not currently on an active shift" },
        409,
      );
    }

    // 3. Rate limit: max 1 ping per staff member per 60 seconds
    const oneMinuteAgo = new Date(Date.now() - 60_000).toISOString();
    const { data: recentPing } = await admin
      .from("ping_requests")
      .select("id, created_at")
      .eq("staff_id", staff.id)
      .gte("created_at", oneMinuteAgo)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    if (recentPing) {
      return jsonResponse(
        { error: "Rate limit: wait 60 seconds between pings for this staff member" },
        429,
      );
    }

    // 4. Insert ping_requests row
    const initialStatus = staff.fcm_token ? "sent" : "no_response";
    const { data: pingRow, error: pingErr } = await admin
      .from("ping_requests")
      .insert({
        team_id: manager.team_id,
        staff_id: staff.id,
        requested_by: manager.id,
        status: initialStatus,
        error_detail: staff.fcm_token ? null : "Staff device has no registered push token",
        answered_at: staff.fcm_token ? null : new Date().toISOString(),
      })
      .select("*")
      .single();

    if (pingErr || !pingRow) {
      return jsonResponse({ error: pingErr?.message ?? "Insert failed" }, 500);
    }

    await admin.from("audit_log").insert({
      team_id: manager.team_id,
      actor_id: manager.id,
      action: "ping_requested",
      target_type: "profile",
      target_id: staff.id,
      details: { ping_id: pingRow.id, shift_id: activeShift.id },
    });

    // 5. Dispatch FCM high-priority data push
    let pushResult: { ok: boolean; error?: string } = { ok: false, error: "No FCM token" };
    if (staff.fcm_token) {
      pushResult = await sendHighPriorityDataPush(staff.fcm_token, {
        type: "ping",
        ping_id: pingRow.id,
        shift_id: activeShift.id,
        requested_by: manager.name,
        requested_at: pingRow.created_at,
      });

      if (!pushResult.ok) {
        await admin
          .from("ping_requests")
          .update({
            status: "no_response",
            error_detail: `Push delivery failed: ${pushResult.error}`,
            answered_at: new Date().toISOString(),
          })
          .eq("id", pingRow.id);
      }
    }

    return jsonResponse({
      ping: pingRow,
      push_dispatched: pushResult.ok,
      push_error: pushResult.error ?? null,
    });
  } catch (err) {
    if (err instanceof Response) return err;
    return jsonResponse(
      { error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
