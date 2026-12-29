import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { requireSeniorManager } from "../_shared/supabase.ts";

function generateTempPassword(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789!@#";
  const bytes = new Uint8Array(12);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => chars[b % chars.length]).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { admin, manager } = await requireSeniorManager(req);
    const body = await req.json();
    const name = String(body.name ?? "").trim();
    const phone = String(body.phone ?? "").trim() || null;
    const rawEmail = String(body.email ?? "").trim().toLowerCase();
    const password = String(body.password ?? "").trim() || generateTempPassword();

    if (!name || !rawEmail) {
      return jsonResponse({ error: "Name and email are required" }, 400);
    }

    // Create auth user with email_confirm=true to avoid Supabase Free SMTP rate limits
    const { data: created, error: createErr } = await admin.auth.admin.createUser({
      email: rawEmail,
      password,
      email_confirm: true,
      user_metadata: { name, role: "staff" },
    });

    if (createErr || !created.user) {
      return jsonResponse(
        { error: createErr?.message ?? "Failed to create auth user" },
        400,
      );
    }

    const { error: profErr } = await admin.from("profiles").insert({
      id: created.user.id,
      team_id: manager.team_id,
      name,
      phone,
      email: rawEmail,
      role: "staff",
      active: true,
    });

    if (profErr) {
      await admin.auth.admin.deleteUser(created.user.id);
      return jsonResponse({ error: profErr.message }, 500);
    }

    await admin.from("audit_log").insert({
      team_id: manager.team_id,
      actor_id: manager.id,
      action: "staff_account_created",
      target_type: "profile",
      target_id: created.user.id,
      details: { name, email: rawEmail, phone },
    });

    return jsonResponse({
      user_id: created.user.id,
      email: rawEmail,
      temporary_password: password,
    }, 201);
  } catch (err) {
    if (err instanceof Response) return err;
    return jsonResponse(
      { error: err instanceof Error ? err.message : String(err) },
      500,
    );
  }
});
