-- Work Tracker — Postgres RPCs, Anti-Spoofing, Privacy Guards & Audit Helpers

-- ---------------------------------------------------------------------------
-- 1. Haversine distance (meters)
-- ---------------------------------------------------------------------------
create or replace function public.haversine_distance_m(
  lat1 double precision,
  lng1 double precision,
  lat2 double precision,
  lng2 double precision
)
returns double precision
language plpgsql
immutable
as $$
declare
  r constant double precision := 6371000.0;
  dlat double precision := radians(lat2 - lat1);
  dlng double precision := radians(lng2 - lng1);
  a double precision;
begin
  a := sin(dlat / 2.0) ^ 2
       + cos(radians(lat1)) * cos(radians(lat2)) * sin(dlng / 2.0) ^ 2;
  return 2.0 * r * asin(least(1.0, sqrt(a)));
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Internal notification & audit helpers
-- ---------------------------------------------------------------------------
create or replace function public._notify_team_managers(
  p_team_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_data jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (team_id, user_id, type, title, body, data)
  select p_team_id, p.id, p_type, p_title, p_body, p_data
  from public.profiles p
  where p.team_id = p_team_id
    and p.role = 'senior_manager'
    and p.active = true;
end;
$$;

create or replace function public._write_audit(
  p_team_id uuid,
  p_actor_id uuid,
  p_action text,
  p_target_type text,
  p_target_id text,
  p_details jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.audit_log (team_id, actor_id, action, target_type, target_id, details)
  values (p_team_id, p_actor_id, p_action, p_target_type, p_target_id, p_details);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Register device & single-device enforcement
-- ---------------------------------------------------------------------------
create or replace function public.register_device(
  p_device_id text,
  p_fcm_token text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_device_changed boolean := false;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found then
    raise exception 'Active profile not found';
  end if;

  if v_profile.device_id is not null and v_profile.device_id <> p_device_id then
    v_device_changed := true;
  end if;

  update public.profiles
  set device_id = p_device_id,
      device_updated_at = case when v_device_changed or device_id is null then now() else device_updated_at end,
      fcm_token = coalesce(p_fcm_token, fcm_token)
  where id = v_profile.id;

  if v_device_changed and v_profile.role = 'staff' then
    perform public._notify_team_managers(
      v_profile.team_id,
      'new_device_signin',
      'New device sign-in',
      v_profile.name || ' signed in on a new device. Previous session signed out.',
      jsonb_build_object('staff_id', v_profile.id, 'new_device_id', p_device_id)
    );
    perform public._write_audit(
      v_profile.team_id,
      v_profile.id,
      'new_device_signin',
      'profile',
      v_profile.id::text,
      jsonb_build_object('previous_device_id', v_profile.device_id, 'new_device_id', p_device_id)
    );
  end if;

  return jsonb_build_object('device_changed', v_device_changed);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Record staff privacy consent
-- ---------------------------------------------------------------------------
create or replace function public.record_consent(p_consent_version text)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := now();
  v_team_id uuid;
begin
  update public.profiles
  set consent_at = v_now,
      consent_version = p_consent_version
  where id = auth.uid() and active = true
  returning team_id into v_team_id;

  if v_team_id is null then
    raise exception 'Active profile not found';
  end if;

  perform public._write_audit(
    v_team_id,
    auth.uid(),
    'consent_recorded',
    'profile',
    auth.uid()::text,
    jsonb_build_object('consent_version', p_consent_version)
  );

  return v_now;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Report device health (location off / permission revoked / battery opt)
-- ---------------------------------------------------------------------------
create or replace function public.update_device_health(p_health jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_on_shift boolean;
  v_perm_revoked boolean;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found then
    raise exception 'Active profile not found';
  end if;

  update public.profiles
  set device_health = coalesce(p_health, '{}'::jsonb) || jsonb_build_object('updated_at', now())
  where id = v_profile.id;

  if v_profile.role = 'staff' then
    select exists (
      select 1 from public.shifts
      where staff_id = v_profile.id
        and status in ('checked_in', 'on_shift')
    ) into v_on_shift;

    v_perm_revoked := coalesce((p_health->>'location_permission_granted')::boolean, true) = false
                      or coalesce((p_health->>'location_service_enabled')::boolean, true) = false;

    if v_on_shift and v_perm_revoked then
      perform public._notify_team_managers(
        v_profile.team_id,
        'permission_revoked',
        'Location issue on shift',
        v_profile.name || ' has location services disabled or permission revoked while on shift.',
        jsonb_build_object('staff_id', v_profile.id, 'device_health', p_health)
      );
    end if;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Internal location point insertion with shift gate & anti-spoofing
-- ---------------------------------------------------------------------------
create or replace function public._insert_verified_location_point(
  p_staff_id uuid,
  p_shift_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision,
  p_battery_pct integer,
  p_source public.location_source,
  p_is_mock boolean,
  p_recorded_at timestamptz,
  p_requested_by uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_prev public.location_points%rowtype;
  v_dist_m double precision;
  v_dt_sec double precision;
  v_speed_kmh double precision := null;
  v_impossible boolean := false;
  v_point_id uuid;
begin
  select * into v_profile from public.profiles where id = p_staff_id;

  -- Impossible-travel detection against the most recent point on this shift
  select * into v_prev
  from public.location_points
  where staff_id = p_staff_id
    and shift_id = p_shift_id
    and recorded_at < p_recorded_at
  order by recorded_at desc
  limit 1;

  if found then
    v_dist_m := public.haversine_distance_m(v_prev.lat, v_prev.lng, p_lat, p_lng);
    v_dt_sec := extract(epoch from (p_recorded_at - v_prev.recorded_at));
    if v_dt_sec > 0 then
      v_speed_kmh := (v_dist_m / 1000.0) / (v_dt_sec / 3600.0);
      if v_dist_m >= 1000.0 and v_speed_kmh > 180.0 then
        v_impossible := true;
      end if;
    end if;
  end if;

  insert into public.location_points (
    team_id, staff_id, shift_id, lat, lng, accuracy_m, battery_pct,
    source, is_mock, speed_kmh, impossible_travel, requested_by, recorded_at
  )
  values (
    v_profile.team_id, p_staff_id, p_shift_id, p_lat, p_lng, p_accuracy_m,
    p_battery_pct, p_source, coalesce(p_is_mock, false), v_speed_kmh,
    v_impossible, p_requested_by, p_recorded_at
  )
  returning id into v_point_id;

  update public.profiles
  set last_lat = p_lat,
      last_lng = p_lng,
      last_accuracy_m = p_accuracy_m,
      last_location_at = p_recorded_at,
      last_battery_pct = coalesce(p_battery_pct, last_battery_pct),
      last_is_mock = coalesce(p_is_mock, false),
      last_impossible_travel = v_impossible
  where id = p_staff_id;

  if coalesce(p_is_mock, false) then
    perform public._notify_team_managers(
      v_profile.team_id,
      'mock_location_detected',
      'Mock GPS detected',
      v_profile.name || ' submitted a mocked GPS fix (' || p_source::text || ').',
      jsonb_build_object('staff_id', p_staff_id, 'location_point_id', v_point_id)
    );
  elsif v_impossible then
    perform public._notify_team_managers(
      v_profile.team_id,
      'impossible_travel',
      'Impossible travel speed detected',
      v_profile.name || ' moved at ' || round(v_speed_kmh::numeric, 0) || ' km/h between consecutive fixes.',
      jsonb_build_object('staff_id', p_staff_id, 'speed_kmh', v_speed_kmh, 'location_point_id', v_point_id)
    );
  end if;

  return v_point_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Submit periodic / general location point (strict active-shift & consent gate)
-- ---------------------------------------------------------------------------
create or replace function public.submit_location_point(
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision,
  p_battery_pct integer,
  p_source public.location_source default 'periodic',
  p_is_mock boolean default false,
  p_recorded_at timestamptz default now()
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_shift public.shifts%rowtype;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found then
    raise exception 'Active profile not found';
  end if;

  if v_profile.consent_at is null then
    raise exception 'Location consent has not been recorded';
  end if;

  select * into v_shift
  from public.shifts
  where staff_id = v_profile.id
    and status in ('checked_in', 'on_shift')
  order by planned_start desc
  limit 1;

  if not found then
    raise exception 'Cannot upload location outside an active shift';
  end if;

  return public._insert_verified_location_point(
    v_profile.id, v_shift.id, p_lat, p_lng, p_accuracy_m,
    p_battery_pct, p_source, p_is_mock, p_recorded_at, null
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Submit Ping response (success or explicit failure state)
-- ---------------------------------------------------------------------------
create or replace function public.submit_ping_response(
  p_ping_id uuid,
  p_status public.ping_status,
  p_lat double precision default null,
  p_lng double precision default null,
  p_accuracy_m double precision default null,
  p_battery_pct integer default null,
  p_is_mock boolean default false,
  p_recorded_at timestamptz default now(),
  p_error_detail text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ping public.ping_requests%rowtype;
  v_profile public.profiles%rowtype;
  v_shift public.shifts%rowtype;
  v_point_id uuid := null;
begin
  select * into v_ping from public.ping_requests where id = p_ping_id;
  if not found or v_ping.staff_id <> auth.uid() then
    raise exception 'Ping request not found for caller';
  end if;

  select * into v_profile from public.profiles where id = auth.uid() and active = true;

  select * into v_shift
  from public.shifts
  where staff_id = auth.uid()
    and status in ('checked_in', 'on_shift')
  order by planned_start desc
  limit 1;

  if p_status = 'answered' then
    if v_profile.consent_at is null or not found then
      update public.ping_requests
      set status = 'outside_shift',
          error_detail = 'Staff is not currently on an active shift or missing consent',
          answered_at = now()
      where id = p_ping_id;
      return jsonb_build_object('status', 'outside_shift');
    end if;

    v_point_id := public._insert_verified_location_point(
      auth.uid(), v_shift.id, p_lat, p_lng, p_accuracy_m,
      p_battery_pct, 'ping', p_is_mock, p_recorded_at, v_ping.requested_by
    );
  end if;

  update public.ping_requests
  set status = p_status,
      location_point_id = v_point_id,
      error_detail = p_error_detail,
      answered_at = now()
  where id = p_ping_id;

  if p_status <> 'answered' then
    perform public._notify_team_managers(
      v_profile.team_id,
      'ping_failed',
      'Ping failed: ' || v_profile.name,
      'Reason: ' || replace(p_status::text, '_', ' ') || coalesce(' (' || p_error_detail || ')', ''),
      jsonb_build_object('ping_id', p_ping_id, 'staff_id', auth.uid(), 'status', p_status)
    );
  end if;

  return jsonb_build_object('status', p_status, 'location_point_id', v_point_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Process HQ Geofence event (ENTER / EXIT with debounce, accuracy & shift window)
-- ---------------------------------------------------------------------------
create or replace function public.process_geofence_event(
  p_hq_id uuid,
  p_event public.geofence_event_type,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision,
  p_battery_pct integer default null,
  p_is_mock boolean default false,
  p_wifi_matched boolean default false,
  p_recorded_at timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_team public.teams%rowtype;
  v_hq public.hq_locations%rowtype;
  v_shift public.shifts%rowtype;
  v_recent_dup boolean;
  v_late_min integer := 0;
  v_is_late boolean := false;
  v_action text := 'ignored';
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found or v_profile.consent_at is null then
    raise exception 'Active consented profile required';
  end if;

  select * into v_team from public.teams where id = v_profile.team_id;
  select * into v_hq from public.hq_locations where id = p_hq_id and team_id = v_profile.team_id and active = true;
  if not found then
    raise exception 'Active HQ location not found';
  end if;

  -- Find a shift whose window covers p_recorded_at
  select * into v_shift
  from public.shifts
  where staff_id = v_profile.id
    and status in ('scheduled', 'checked_in', 'on_shift')
    and p_recorded_at between (planned_start - make_interval(mins => v_team.checkin_window_before_min))
                          and (planned_end + interval '60 minutes')
  order by planned_start asc
  limit 1;

  -- Strictly ignore outside shift window (do not store location)
  if not found then
    return jsonb_build_object('accepted', false, 'reason', 'outside_shift_window');
  end if;

  -- Accuracy guard: accuracy must be <= HQ radius
  if p_accuracy_m > v_hq.radius_m then
    insert into public.geofence_events (
      team_id, staff_id, shift_id, hq_id, event, lat, lng, accuracy_m,
      wifi_matched, recorded_at, accepted, reject_reason
    ) values (
      v_profile.team_id, v_profile.id, v_shift.id, v_hq.id, p_event, p_lat, p_lng,
      p_accuracy_m, p_wifi_matched, p_recorded_at, false, 'accuracy_exceeds_radius'
    );
    return jsonb_build_object('accepted', false, 'reason', 'accuracy_exceeds_radius');
  end if;

  -- 5-minute debounce for same event type
  select exists (
    select 1 from public.geofence_events
    where staff_id = v_profile.id
      and hq_id = v_hq.id
      and event = p_event
      and accepted = true
      and recorded_at > (p_recorded_at - interval '5 minutes')
  ) into v_recent_dup;

  if v_recent_dup then
    return jsonb_build_object('accepted', false, 'reason', 'debounced_within_5m');
  end if;

  -- Accept event
  insert into public.geofence_events (
    team_id, staff_id, shift_id, hq_id, event, lat, lng, accuracy_m,
    wifi_matched, recorded_at, accepted
  ) values (
    v_profile.team_id, v_profile.id, v_shift.id, v_hq.id, p_event, p_lat, p_lng,
    p_accuracy_m, p_wifi_matched, p_recorded_at, true
  );

  if p_event = 'enter' and v_shift.status = 'scheduled' then
    v_late_min := greatest(0, floor(extract(epoch from (p_recorded_at - v_shift.planned_start)) / 60.0)::integer);
    v_is_late := v_late_min >= v_team.late_threshold_min;

    update public.shifts
    set status = 'checked_in',
        check_in_at = p_recorded_at,
        check_in_method = 'geofence',
        is_late = v_is_late,
        late_minutes = v_late_min
    where id = v_shift.id;

    perform public._insert_verified_location_point(
      v_profile.id, v_shift.id, p_lat, p_lng, p_accuracy_m,
      p_battery_pct, 'check_in', p_is_mock, p_recorded_at, null
    );

    perform public._notify_team_managers(
      v_profile.team_id,
      'hq_arrival',
      v_profile.name || ' arrived at ' || v_hq.name,
      'Automatic HQ geofence check-in' || case when v_is_late then ' (' || v_late_min || ' min late)' else '' end || '.',
      jsonb_build_object('staff_id', v_profile.id, 'shift_id', v_shift.id, 'hq_id', v_hq.id)
    );
    v_action := 'checked_in';

  elsif p_event = 'exit' and v_shift.status in ('checked_in', 'on_shift') then
    if v_team.hq_exit_checkout_window_min > 0
       and p_recorded_at >= (v_shift.planned_end - make_interval(mins => v_team.hq_exit_checkout_window_min)) then
      update public.shifts
      set status = 'completed',
          check_out_at = p_recorded_at,
          check_out_method = 'geofence'
      where id = v_shift.id;

      perform public._notify_team_managers(
        v_profile.team_id,
        'shift_checkout',
        v_profile.name || ' checked out',
        'Automatic geofence check-out at end of shift.',
        jsonb_build_object('staff_id', v_profile.id, 'shift_id', v_shift.id)
      );
      v_action := 'checked_out';
    elsif v_shift.status = 'checked_in' then
      update public.shifts
      set status = 'on_shift',
          left_hq_at = p_recorded_at
      where id = v_shift.id;

      perform public._notify_team_managers(
        v_profile.team_id,
        'hq_departure',
        v_profile.name || ' left ' || v_hq.name,
        'Staff departed HQ and is now in the field.',
        jsonb_build_object('staff_id', v_profile.id, 'shift_id', v_shift.id)
      );
      v_action := 'left_hq';
    end if;
  end if;

  return jsonb_build_object('accepted', true, 'action', v_action, 'shift_id', v_shift.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 10. Manual verified HQ check-in fallback & manual End Shift
-- ---------------------------------------------------------------------------
create or replace function public.manual_check_in(
  p_shift_id uuid,
  p_hq_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision,
  p_battery_pct integer default null,
  p_is_mock boolean default false,
  p_recorded_at timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_team public.teams%rowtype;
  v_hq public.hq_locations%rowtype;
  v_shift public.shifts%rowtype;
  v_dist_m double precision;
  v_late_min integer;
  v_is_late boolean;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found or v_profile.consent_at is null then
    raise exception 'Active consented profile required';
  end if;

  select * into v_team from public.teams where id = v_profile.team_id;
  select * into v_hq from public.hq_locations where id = p_hq_id and team_id = v_profile.team_id and active = true;
  select * into v_shift from public.shifts where id = p_shift_id and staff_id = v_profile.id;
  if not found or v_hq.id is null then
    raise exception 'Shift or HQ not found';
  end if;

  if v_shift.status <> 'scheduled' then
    raise exception 'Shift is already in status %', v_shift.status;
  end if;

  v_dist_m := public.haversine_distance_m(p_lat, p_lng, v_hq.lat, v_hq.lng);
  if v_dist_m > v_hq.radius_m then
    raise exception 'Outside HQ radius (% m away, limit % m)', round(v_dist_m::numeric, 0), v_hq.radius_m;
  end if;
  if p_accuracy_m > v_hq.radius_m then
    raise exception 'GPS accuracy (% m) exceeds HQ radius (% m)', round(p_accuracy_m::numeric, 0), v_hq.radius_m;
  end if;

  v_late_min := greatest(0, floor(extract(epoch from (p_recorded_at - v_shift.planned_start)) / 60.0)::integer);
  v_is_late := v_late_min >= v_team.late_threshold_min;

  update public.shifts
  set status = 'checked_in',
      check_in_at = p_recorded_at,
      check_in_method = 'manual',
      is_late = v_is_late,
      late_minutes = v_late_min
  where id = v_shift.id;

  perform public._insert_verified_location_point(
    v_profile.id, v_shift.id, p_lat, p_lng, p_accuracy_m,
    p_battery_pct, 'check_in', p_is_mock, p_recorded_at, null
  );

  perform public._notify_team_managers(
    v_profile.team_id,
    'hq_arrival',
    v_profile.name || ' checked in at ' || v_hq.name,
    'Manual GPS-verified check-in (' || round(v_dist_m::numeric, 0) || ' m from HQ).',
    jsonb_build_object('staff_id', v_profile.id, 'shift_id', v_shift.id)
  );

  return jsonb_build_object('status', 'checked_in', 'distance_m', round(v_dist_m::numeric, 1), 'late_minutes', v_late_min);
end;
$$;

create or replace function public.end_shift(
  p_shift_id uuid,
  p_recorded_at timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
  v_shift public.shifts%rowtype;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  select * into v_shift from public.shifts where id = p_shift_id and staff_id = auth.uid();
  if not found then
    raise exception 'Shift not found';
  end if;

  if v_shift.status not in ('checked_in', 'on_shift') then
    raise exception 'Shift is not currently active';
  end if;

  update public.shifts
  set status = 'completed',
      check_out_at = p_recorded_at,
      check_out_method = 'manual'
  where id = v_shift.id;

  perform public._notify_team_managers(
    v_profile.team_id,
    'shift_checkout',
    v_profile.name || ' ended shift',
    'Manual shift check-out recorded. Location tracking stopped.',
    jsonb_build_object('staff_id', v_profile.id, 'shift_id', v_shift.id)
  );

  return jsonb_build_object('status', 'completed', 'check_out_at', p_recorded_at);
end;
$$;

-- ---------------------------------------------------------------------------
-- 11. Manager shift override (audit-logged with mandatory reason)
-- ---------------------------------------------------------------------------
create or replace function public.override_shift(
  p_shift_id uuid,
  p_status public.shift_status,
  p_reason text,
  p_check_in_at timestamptz default null,
  p_check_out_at timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_manager public.profiles%rowtype;
  v_shift public.shifts%rowtype;
begin
  select * into v_manager from public.profiles where id = auth.uid() and role = 'senior_manager' and active = true;
  if not found then
    raise exception 'Only an active senior manager can override shifts';
  end if;

  if p_reason is null or length(trim(p_reason)) < 3 then
    raise exception 'An override reason is required';
  end if;

  select * into v_shift from public.shifts where id = p_shift_id and team_id = v_manager.team_id;
  if not found then
    raise exception 'Shift not found in manager team';
  end if;

  update public.shifts
  set status = p_status,
      check_in_at = coalesce(p_check_in_at, case when p_status in ('checked_in', 'on_shift', 'completed') and check_in_at is null then now() else check_in_at end),
      check_in_method = case when p_check_in_at is not null or (p_status in ('checked_in', 'on_shift', 'completed') and check_in_method is null) then 'override' else check_in_method end,
      check_out_at = coalesce(p_check_out_at, case when p_status = 'completed' and check_out_at is null then now() else check_out_at end),
      check_out_method = case when p_check_out_at is not null or (p_status = 'completed' and check_out_method is null) then 'override' else check_out_method end,
      override_reason = trim(p_reason),
      override_by = v_manager.id
  where id = v_shift.id;

  perform public._write_audit(
    v_manager.team_id,
    v_manager.id,
    'shift_override',
    'shift',
    v_shift.id::text,
    jsonb_build_object(
      'previous_status', v_shift.status,
      'new_status', p_status,
      'reason', trim(p_reason)
    )
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 12. Update visit status with timestamps & optional location stamp
-- ---------------------------------------------------------------------------
create or replace function public.update_visit_status(
  p_visit_id uuid,
  p_status public.visit_status,
  p_cancel_reason text default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_accuracy_m double precision default null,
  p_battery_pct integer default null,
  p_is_mock boolean default false,
  p_recorded_at timestamptz default now()
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor public.profiles%rowtype;
  v_visit public.visits%rowtype;
  v_shift public.shifts%rowtype;
  v_entry jsonb;
begin
  select * into v_actor from public.profiles where id = auth.uid() and active = true;
  if not found then
    raise exception 'Active profile not found';
  end if;

  select * into v_visit from public.visits where id = p_visit_id and team_id = v_actor.team_id;
  if not found then
    raise exception 'Visit not found';
  end if;

  if v_actor.role = 'staff' and v_visit.staff_id <> v_actor.id then
    raise exception 'Staff can only update their own visits';
  end if;

  if p_status = 'cancelled' and (p_cancel_reason is null or length(trim(p_cancel_reason)) < 3) then
    raise exception 'Cancel reason is required';
  end if;

  -- Stamp location only when staff has an active shift & consent
  if p_lat is not null and p_lng is not null and v_actor.role = 'staff' and v_actor.consent_at is not null then
    select * into v_shift
    from public.shifts
    where staff_id = v_actor.id
      and status in ('checked_in', 'on_shift')
    order by planned_start desc
    limit 1;

    if found then
      perform public._insert_verified_location_point(
        v_actor.id, v_shift.id, p_lat, p_lng, coalesce(p_accuracy_m, 25),
        p_battery_pct, 'visit_event', p_is_mock, p_recorded_at, null
      );
    end if;
  end if;

  v_entry := jsonb_build_object(
    'status', p_status,
    'at', p_recorded_at,
    'by', v_actor.id,
    'lat', p_lat,
    'lng', p_lng,
    'note', p_cancel_reason
  );

  update public.visits
  set status = p_status,
      cancel_reason = case when p_status = 'cancelled' then trim(p_cancel_reason) else cancel_reason end,
      status_history = coalesce(status_history, '[]'::jsonb) || jsonb_build_array(v_entry)
  where id = v_visit.id;

  if p_status in ('completed', 'cancelled') then
    perform public._notify_team_managers(
      v_visit.team_id,
      'visit_' || p_status::text,
      'Visit ' || v_visit.patient_ref || ' ' || p_status::text,
      v_actor.name || ' marked visit in ' || v_visit.area || ' as ' || p_status::text
        || case when p_status = 'cancelled' then ' (' || trim(p_cancel_reason) || ')' else '' end || '.',
      jsonb_build_object('visit_id', v_visit.id, 'staff_id', v_visit.staff_id, 'status', p_status)
    );
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 13. Notify manager of low-battery periodic tracking pause
-- ---------------------------------------------------------------------------
create or replace function public.notify_low_battery_pause(p_battery_pct integer)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles%rowtype;
begin
  select * into v_profile from public.profiles where id = auth.uid() and active = true;
  if not found then
    return;
  end if;

  update public.profiles set last_battery_pct = p_battery_pct where id = v_profile.id;

  perform public._notify_team_managers(
    v_profile.team_id,
    'low_battery_pause',
    'Tracking paused (low battery)',
    v_profile.name || ' periodic tracking paused at ' || p_battery_pct || '% battery.',
    jsonb_build_object('staff_id', v_profile.id, 'battery_pct', p_battery_pct)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 14. Record audit log for CSV export
-- ---------------------------------------------------------------------------
create or replace function public.log_attendance_export(p_from date, p_to date, p_row_count integer)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_manager public.profiles%rowtype;
begin
  select * into v_manager from public.profiles where id = auth.uid() and role = 'senior_manager' and active = true;
  if not found then
    raise exception 'Only senior manager can log exports';
  end if;

  perform public._write_audit(
    v_manager.team_id,
    v_manager.id,
    'attendance_csv_export',
    'attendance',
    p_from::text || '..' || p_to::text,
    jsonb_build_object('from', p_from, 'to', p_to, 'row_count', p_row_count)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 15. Expire pings older than 60 seconds -> no_response + manager notification
-- ---------------------------------------------------------------------------
create or replace function public.expire_stale_pings()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ping record;
  v_count integer := 0;
begin
  for v_ping in
    select pr.id, pr.team_id, pr.staff_id, p.name as staff_name
    from public.ping_requests pr
    join public.profiles p on p.id = pr.staff_id
    where pr.status = 'sent'
      and pr.created_at < now() - interval '60 seconds'
  loop
    update public.ping_requests
    set status = 'no_response',
        error_detail = 'No response within 60 seconds (phone off, offline, or app killed)',
        answered_at = now()
    where id = v_ping.id;

    perform public._notify_team_managers(
      v_ping.team_id,
      'ping_no_response',
      'Ping timed out: ' || v_ping.staff_name,
      'No response within 60 s. Showing last known location on the team board.',
      jsonb_build_object('ping_id', v_ping.id, 'staff_id', v_ping.staff_id)
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;
