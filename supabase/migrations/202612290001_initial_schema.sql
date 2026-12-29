-- Work Tracker — Initial Postgres Schema (Supabase Free Tier)
-- Aligns with project.md v1.1 §6

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------

create type public.user_role as enum ('senior_manager', 'staff');

create type public.shift_status as enum (
  'scheduled',
  'checked_in',
  'on_shift',
  'completed',
  'absent',
  'cancelled'
);

create type public.attendance_method as enum ('geofence', 'manual', 'override');

create type public.visit_priority as enum ('low', 'normal', 'high', 'urgent');

create type public.visit_status as enum (
  'assigned',
  'en_route',
  'arrived',
  'in_visit',
  'completed',
  'cancelled'
);

create type public.location_source as enum (
  'ping',
  'periodic',
  'check_in',
  'visit_event'
);

create type public.ping_status as enum (
  'sent',
  'answered',
  'no_response',
  'location_off',
  'permission_denied',
  'gps_timeout',
  'outside_shift'
);

create type public.geofence_event_type as enum ('enter', 'exit');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.teams (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  manager_id uuid references auth.users (id) on delete set null,
  late_threshold_min integer not null default 15 check (late_threshold_min between 1 and 180),
  checkin_window_before_min integer not null default 60 check (checkin_window_before_min between 5 and 240),
  hq_exit_checkout_window_min integer not null default 30 check (hq_exit_checkout_window_min between 0 and 180),
  default_periodic_tracking boolean not null default false,
  default_periodic_interval_min integer not null default 15 check (default_periodic_interval_min in (15, 30)),
  low_battery_threshold_pct integer not null default 15 check (low_battery_threshold_pct between 5 and 50),
  location_retention_days integer not null default 90 check (location_retention_days between 7 and 365),
  allow_visit_address_notes boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  name text not null,
  phone text,
  email text not null,
  role public.user_role not null default 'staff',
  active boolean not null default true,
  device_id text,
  device_updated_at timestamptz,
  fcm_token text,
  consent_at timestamptz,
  consent_version text,
  last_lat double precision,
  last_lng double precision,
  last_accuracy_m double precision,
  last_location_at timestamptz,
  last_battery_pct integer check (last_battery_pct is null or last_battery_pct between 0 and 100),
  last_is_mock boolean not null default false,
  last_impossible_travel boolean not null default false,
  device_health jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.hq_locations (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  name text not null,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  radius_m integer not null default 500 check (radius_m between 50 and 5000),
  wifi_ssids text[] not null default '{}'::text[],
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.shift_templates (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  name text not null,
  start_time time not null,
  end_time time not null,
  created_at timestamptz not null default now()
);

create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  staff_id uuid not null references public.profiles (id) on delete cascade,
  template_id uuid references public.shift_templates (id) on delete set null,
  shift_date date not null,
  planned_start timestamptz not null,
  planned_end timestamptz not null,
  check_in_at timestamptz,
  check_in_method public.attendance_method,
  left_hq_at timestamptz,
  check_out_at timestamptz,
  check_out_method public.attendance_method,
  status public.shift_status not null default 'scheduled',
  is_late boolean not null default false,
  late_minutes integer not null default 0 check (late_minutes >= 0),
  late_notified_at timestamptz,
  periodic_tracking_enabled boolean,
  periodic_interval_min integer check (periodic_interval_min is null or periodic_interval_min in (15, 30)),
  override_reason text,
  override_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint shifts_end_after_start check (planned_end > planned_start)
);

create table public.visits (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  staff_id uuid not null references public.profiles (id) on delete cascade,
  patient_ref text not null,
  area text not null,
  address_note text,
  scheduled_start timestamptz not null,
  scheduled_end timestamptz not null,
  priority public.visit_priority not null default 'normal',
  status public.visit_status not null default 'assigned',
  cancel_reason text,
  status_history jsonb not null default '[]'::jsonb,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint visits_end_after_start check (scheduled_end > scheduled_start)
);

create table public.location_points (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  staff_id uuid not null references public.profiles (id) on delete cascade,
  shift_id uuid not null references public.shifts (id) on delete cascade,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  accuracy_m double precision not null check (accuracy_m >= 0),
  battery_pct integer check (battery_pct is null or battery_pct between 0 and 100),
  source public.location_source not null,
  is_mock boolean not null default false,
  speed_kmh double precision,
  impossible_travel boolean not null default false,
  requested_by uuid references public.profiles (id) on delete set null,
  recorded_at timestamptz not null,
  received_at timestamptz not null default now()
);

create table public.ping_requests (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  staff_id uuid not null references public.profiles (id) on delete cascade,
  requested_by uuid not null references public.profiles (id) on delete cascade,
  status public.ping_status not null default 'sent',
  location_point_id uuid references public.location_points (id) on delete set null,
  error_detail text,
  created_at timestamptz not null default now(),
  answered_at timestamptz
);

create table public.geofence_events (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  staff_id uuid not null references public.profiles (id) on delete cascade,
  shift_id uuid references public.shifts (id) on delete set null,
  hq_id uuid not null references public.hq_locations (id) on delete cascade,
  event public.geofence_event_type not null,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  accuracy_m double precision not null check (accuracy_m >= 0),
  wifi_matched boolean not null default false,
  recorded_at timestamptz not null,
  accepted boolean not null default false,
  reject_reason text,
  created_at timestamptz not null default now()
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  type text not null,
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.audit_log (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.teams (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  action text not null,
  target_type text not null,
  target_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Indexes
-- ---------------------------------------------------------------------------

create index idx_profiles_team_role on public.profiles (team_id, role, active);
create index idx_hq_locations_team_active on public.hq_locations (team_id, active);
create index idx_shifts_team_date on public.shifts (team_id, shift_date desc);
create index idx_shifts_staff_window on public.shifts (staff_id, planned_start, planned_end);
create index idx_shifts_status_late on public.shifts (status, planned_start) where status = 'scheduled';
create index idx_visits_team_start on public.visits (team_id, scheduled_start desc);
create index idx_visits_staff_status on public.visits (staff_id, status);
create index idx_location_points_staff_time on public.location_points (staff_id, recorded_at desc);
create index idx_location_points_team_received on public.location_points (team_id, received_at);
create index idx_ping_requests_staff_created on public.ping_requests (staff_id, created_at desc);
create index idx_ping_requests_sent on public.ping_requests (status, created_at) where status = 'sent';
create index idx_geofence_events_staff_time on public.geofence_events (staff_id, recorded_at desc);
create index idx_notifications_user_unread on public.notifications (user_id, created_at desc);
create index idx_audit_log_team_created on public.audit_log (team_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Realtime publication
-- ---------------------------------------------------------------------------

alter publication supabase_realtime add table
  public.profiles,
  public.shifts,
  public.visits,
  public.ping_requests,
  public.notifications;
