import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

export function createServiceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) {
    throw new Error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY");
  }
  return createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
}

export async function requireSeniorManager(req: Request): Promise<{
  admin: SupabaseClient;
  manager: { id: string; team_id: string; name: string; role: string };
}> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) {
    throw new Response(JSON.stringify({ error: "Missing bearer token" }), {
      status: 401,
    });
  }
  const token = authHeader.slice(7);
  const admin = createServiceClient();

  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData.user) {
    throw new Response(JSON.stringify({ error: "Invalid session token" }), {
      status: 401,
    });
  }

  const { data: profile, error: profErr } = await admin
    .from("profiles")
    .select("id, team_id, name, role, active")
    .eq("id", userData.user.id)
    .single();

  if (profErr || !profile || !profile.active || profile.role !== "senior_manager") {
    throw new Response(
      JSON.stringify({ error: "Senior Manager role required" }),
      { status: 403 },
    );
  }

  return { admin, manager: profile };
}
