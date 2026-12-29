-- Work Tracker — Row Level Security Policies
-- Never trust client-supplied role flags; resolve role & team_id via SECURITY DEFINER helpers.

create or replace function public.auth_role()
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid() and active = true;
$$;

create or replace function public.auth_team_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select team_id from public.profiles where id = auth.uid() and active = true;
$$;

create or replace function public.is_senior_manager()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role = 'senior_manager'
      and active = true
  );
$$;

-- Enable RLS on all public tables
alter table public.teams enable row level security;
alter table public.profiles enable row level security;
alter table public.hq_locations enable row level security;
alter table public.shift_templates enable row level security;
alter table public.shifts enable row level security;
alter table public.visits enable row level security;
alter table public.location_points enable row level security;
alter table public.ping_requests enable row level security;
alter table public.geofence_events enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_log enable row level security;

-- ---------------------------------------------------------------------------
-- teams
-- ---------------------------------------------------------------------------
create policy teams_select_member on public.teams
  for select using (id = public.auth_team_id());

create policy teams_update_manager on public.teams
  for update using (id = public.auth_team_id() and public.is_senior_manager())
  with check (id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create policy profiles_select_self on public.profiles
  for select using (id = auth.uid());

create policy profiles_select_team_manager on public.profiles
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

create policy profiles_update_manager on public.profiles
  for update using (team_id = public.auth_team_id() and public.is_senior_manager())
  with check (team_id = public.auth_team_id() and public.is_senior_manager());

-- Note: Staff profile mutations (device_id, fcm_token, consent_at, device_health)
-- go strictly through validated SECURITY DEFINER RPCs so staff cannot escalate role/team_id.

-- ---------------------------------------------------------------------------
-- hq_locations
-- ---------------------------------------------------------------------------
create policy hq_locations_select_member on public.hq_locations
  for select using (team_id = public.auth_team_id());

create policy hq_locations_write_manager on public.hq_locations
  for all using (team_id = public.auth_team_id() and public.is_senior_manager())
  with check (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- shift_templates
-- ---------------------------------------------------------------------------
create policy shift_templates_select_member on public.shift_templates
  for select using (team_id = public.auth_team_id());

create policy shift_templates_write_manager on public.shift_templates
  for all using (team_id = public.auth_team_id() and public.is_senior_manager())
  with check (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- shifts
-- ---------------------------------------------------------------------------
create policy shifts_select_self on public.shifts
  for select using (staff_id = auth.uid());

create policy shifts_select_manager on public.shifts
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

create policy shifts_insert_manager on public.shifts
  for insert with check (team_id = public.auth_team_id() and public.is_senior_manager());

create policy shifts_update_manager on public.shifts
  for update using (team_id = public.auth_team_id() and public.is_senior_manager())
  with check (team_id = public.auth_team_id() and public.is_senior_manager());

create policy shifts_delete_manager on public.shifts
  for delete using (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- visits
-- ---------------------------------------------------------------------------
create policy visits_select_self on public.visits
  for select using (staff_id = auth.uid());

create policy visits_select_manager on public.visits
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

create policy visits_write_manager on public.visits
  for all using (team_id = public.auth_team_id() and public.is_senior_manager())
  with check (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- location_points (read-only via RLS; inserts strictly through shift-checked RPCs)
-- ---------------------------------------------------------------------------
create policy location_points_select_self on public.location_points
  for select using (staff_id = auth.uid());

create policy location_points_select_manager on public.location_points
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- ping_requests
-- ---------------------------------------------------------------------------
create policy ping_requests_select_self on public.ping_requests
  for select using (staff_id = auth.uid());

create policy ping_requests_select_manager on public.ping_requests
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- geofence_events
-- ---------------------------------------------------------------------------
create policy geofence_events_select_self on public.geofence_events
  for select using (staff_id = auth.uid());

create policy geofence_events_select_manager on public.geofence_events
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());

-- ---------------------------------------------------------------------------
-- notifications
-- ---------------------------------------------------------------------------
create policy notifications_select_self on public.notifications
  for select using (user_id = auth.uid());

create policy notifications_update_self_read on public.notifications
  for update using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- audit_log (append-only via SECURITY DEFINER RPCs / service role; manager read-only)
-- ---------------------------------------------------------------------------
create policy audit_log_select_manager on public.audit_log
  for select using (team_id = public.auth_team_id() and public.is_senior_manager());
