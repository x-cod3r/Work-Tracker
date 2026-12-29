# Work Tracker — Project Spec (Revised)

> **Revision:** v1.1 (2026-12-29) — Finalized technical architecture, Supabase schema & RLS rules, Android 14/15 foreground-service compliance, and configurable MVP defaults for all open product decisions.

## 1. Overview

Work Tracker is a shift-attendance and field-staff location app for a home-care
operation in Cairo and Giza. Staff spend their shifts moving between home
visits, so a fixed fingerprint/attendance device does not work: nobody can
tell who is actually on shift or where they are.

The system has two sides:

- A **Manager app** used by the Senior Manager to see the team, manage
  shifts and visits, and request a staff member's current location at any
  time ("Ping").
- A **Staff app** on each employee's phone that reports attendance and
  location, **only while the employee is on shift**.

The app language is **English** (UI, notifications, and reports). Arabic may
be added later as a second locale; it is out of scope for the MVP.

### Core idea

Continuous GPS tracking all day drains the battery and raises privacy
concerns. Instead:

1. **Ping on demand** — the manager taps "Ping" and the staff phone wakes up,
   takes one fresh GPS fix, and sends it back. The manager sees where the
   employee is right now and confirms they are on shift.
2. **HQ geofence check-in** — the team gathers at a headquarters (HQ) every
   morning. When a staff phone enters the HQ geofence, the app records an
   automatic check-in ("fingerprint") and notifies the manager: "Ahmed
   arrived at HQ". Leaving the geofence records "left HQ" (in field), or
   check-out if within the configured end-of-shift checkout window.
3. **Optional periodic tracking** — during a shift only, the staff app may
   send a location point every 15 or 30 minutes (configurable) so the manager
   has a rough trail without heavy battery cost. This is **off by default**
   and can be enabled per team or per shift.

## 2. Goals

- Replace the fixed fingerprint device with phone-based attendance that works
  for mobile staff.
- Let the Senior Manager confirm, at any moment, that a staff member is on
  shift and see where they are.
- Record HQ arrival/departure automatically every morning.
- Track home-visit status (`assigned` → `en_route` → `arrived` → `in_visit` → `completed` / `cancelled`).
- Keep battery use low and strictly enforce staff privacy outside shifts.

### Non-goals (MVP)

- Payroll calculation (attendance export only; payroll is a later phase).
- Route optimization or dispatch automation.
- Patient medical records. Visits carry only operational data (patient ref
  code, area, time, status), never clinical details or patient PII.
- iOS release in the first milestone (Android first; see §10).

## 3. Roles

### Senior Manager (`senior_manager`)

- Manages staff accounts (create/invite, deactivate, reset device binding),
  teams, team settings, and HQ locations.
- Creates and edits shift templates and daily/weekly shifts; assigns staff.
- Creates home visits and assigns them to staff.
- Sees a live team board (list + Google Map): who is on shift, last known
  location and its age, battery level, device health warnings, current visit
  status, and anti-spoofing flags.
- Sends a Ping to one staff member or to everyone currently on shift.
- Receives push + in-app notifications: HQ arrival/departure, shift start/end,
  missed/late check-in, ping failures (phone off / no GPS / app killed),
  new-device sign-in, low battery pause, and permission revocations.
- Views daily/range attendance history, applies manual overrides (with
  required reason), views audit logs, and exports attendance to CSV.

### Staff (`staff`)

- Signs in with an account created/invited by the manager.
- Completes the mandatory first-run privacy consent screen and Android
  reliability checklist (location, notifications, battery exemption).
- Sees today's shift and assigned visits.
- Checks in/out automatically via HQ geofence, or uses the manual "Check in"
  fallback (verified inside HQ radius via fresh GPS fix) / "End shift".
- Updates visit status: En route, Arrived, Start visit, Complete, Cancelled
  (reason required).
- Responds automatically to manager Pings while on shift (no manual action
  needed; foreground service shows a persistent shift notification and every
  shared location is logged).
- Views their own **Location Share History** (every ping, periodic point,
  check-in, and visit stamp sent, when, accuracy, and who requested it).

### Admin (optional, later)

- Multiple managers/branches, roles and permissions. The MVP assumes one
  Senior Manager and one HQ per team, but the schema scopes data by `team_id`
  so multi-branch expansion requires no breaking migration.

## 4. Features

### 4.1 Authentication & onboarding

- **Account creation without SMTP limits:** Manager creates staff accounts
  via a Supabase Edge Function (`create-staff-account`) using the Supabase
  Admin API (`email_confirm: true`), accepting email (or phone-derived
  identifier) + generated temporary password, bypassing Supabase Free's
  strict built-in email rate limit.
- **Single-device enforcement (anti account-sharing):** Each installation
  generates a persistent `device_id`. On sign-in, the app calls the
  `register_device` RPC. If a staff member's `device_id` changes from a
  previous active device, the backend updates `device_id`, writes an
  `audit_log` entry, and notifies the manager ("‹name› signed in on a new
  device"). The previous device subscribes to its `profiles` row via Realtime
  and automatically signs out when its local `device_id` no longer matches.
- **Consent on first run:** Before any location permission is requested,
  staff must accept the in-app Privacy & Location Consent screen explaining
  what is collected, when (shift only), who sees it, retention, and how to
  review share history. Acceptance records `consent_at` and `consent_version`
  in `profiles`.

### 4.2 Shifts

- Shift templates (e.g., Morning 08:00–16:00, Evening 16:00–00:00, Night
  00:00–08:00) and scheduled daily/weekly roster per employee.
- **Shift state machine:**
  - `scheduled` — upcoming shift, no check-in yet.
  - `checked_in` — staff arrived at HQ (geofence, manual verified, or override).
  - `on_shift` — staff departed HQ (`left_hq_at` recorded) and is in the field.
  - `completed` — staff checked out (`check_out_at` recorded); tracking stopped.
  - `absent` — marked absent (manual or after grace period).
  - `cancelled` — shift cancelled before starting.
- **Late flags:** Tracked orthogonally via `is_late` (bool) and `late_minutes`
  (int) so a shift can be both `checked_in`/`on_shift`/`completed` and late.
- **Late detection:** Scheduled Edge Function (`check-late-shifts`) runs
  every 5–10 minutes; if a `scheduled` shift has no check-in within
  `late_threshold_min` (default 15 min) of `planned_start`, it sets
  `is_late = true`, computes `late_minutes`, and notifies the manager once.
- **Manual override:** Senior Manager can override check-in, check-out, or
  absent status with a mandatory non-empty reason (recorded on the shift and
  in `audit_log`).

### 4.3 HQ geofence check-in/out

- Manager defines HQ location(s): name, latitude/longitude, radius, optional
  `wifi_ssids` for second-factor check-in confidence.
  **Decided: the HQ geofence radius is 500 m** (owner decision, 2026-12-29).
  It remains configurable per HQ location, with 500 m as the default.
- **Shift window guard:** Geofence events are only accepted between
  `planned_start - checkin_window_before_min` (default 60 min) and
  `planned_end + 60 min`. Any event outside this window is discarded on-device
  and never uploaded.
- **On ENTER during shift window:** If shift is `scheduled`, record check-in
  (`check_in_method = 'geofence'`), timestamp, GPS accuracy, optional Wi-Fi
  match; transition shift to `checked_in`; notify manager:
  `"‹name› arrived at HQ"`.
- **On EXIT after check-in:**
  - If within `hq_exit_checkout_window_min` before `planned_end` (default
    **30 min**; configurable to `0` for "left HQ only"): record check-out and
    complete the shift (`check_out_method = 'geofence'`).
  - Otherwise: record `left_hq_at`, transition shift to `on_shift`, and
    notify manager: `"‹name› left HQ"`.
- **Debounce & accuracy:** Ignore duplicate enter/exit events within 5 min;
  reject fixes whose `accuracy_m > radius_m` (log rejected event locally or
  with `accepted = false` during active shift window for diagnostics).
- **Fallback:** Manual "Check in" button takes a fresh high-accuracy GPS fix
  and verifies `distance_to_hq <= radius_m` and `accuracy_m <= radius_m`
  before calling the backend; Manager override remains available if GPS fails.

### 4.4 Ping (on-demand location)

- Manager taps **Ping** on a staff card (or **Ping all on shift** on the
  team board).
- Backend (`ping-staff` / `ping-all-on-shift` Edge Function) validates:
  1. Caller is `senior_manager` in the same team.
  2. Target staff has an active shift (`checked_in` or `on_shift`) and
     recorded consent (`consent_at IS NOT NULL`).
  3. Rate limit: max **1 ping per staff member per 60 seconds**.
- Backend inserts a `ping_requests` row (`status = 'sent'`), writes an
  `audit_log` entry, and dispatches a high-priority FCM v1 data-only message
  (`android.priority = "HIGH"`) signed with `FCM_SERVICE_ACCOUNT_JSON`.
- Staff app (foreground shift service / FCM background handler) wakes up,
  double-checks local shift-active + consent guard, acquires a fresh GPS fix
  (target accuracy ≤ 50 m, timeout 30 s, fallback to last known with age
  labelled), checks `isMocked` and battery %, and submits via the
  `submit_ping_response` RPC.
- Manager UI listens to `ping_requests` via Supabase Realtime (with polling
  fallback) and renders the new pin + accuracy circle + "Updated just now".
- **Explicit failure states:** `no_response` (after 60 s timeout),
  `location_off`, `permission_denied`, `gps_timeout`, `outside_shift`. Manager
  always sees the last known location and its age alongside the error banner.

### 4.5 Optional periodic tracking (battery-aware)

- **Off by default** at the team level; configurable per team or overridden
  per shift (`15` or `30` min interval).
- Runs **strictly during an active shift** (`checked_in` / `on_shift`) inside
  the Android foreground service using balanced-power accuracy.
- **Low-battery protection:** When battery drops below
  `low_battery_threshold_pct` (default **15%**), periodic updates pause
  automatically and notify the manager (`"Periodic tracking paused for ‹name›: low battery (‹pct›%)"`). On-demand Ping still attempts a fix if battery permits.
- **Offline queue:** If offline, points, check-ins, and visit events are
  persisted locally with original `recorded_at` timestamps and flushed with
  exponential backoff when connectivity returns.

### 4.6 Home visits

- **Fields:** `patient_ref` (opaque reference code, e.g. `PT-1042` — no
  patient names or medical data), `area` (Cairo/Giza district, e.g. Maadi,
  Nasr City, Dokki, Sheikh Zayed), optional `address_note` (gated by team
  setting `allow_visit_address_notes`, default `true` with PII warning),
  `scheduled_start`, `scheduled_end`, `assigned_staff_id`, `priority`
  (`low` | `normal` | `high` | `urgent`), `status`, `status_history` (jsonb).
- **Status flow:** `assigned` → `en_route` → `arrived` → `in_visit` →
  `completed` (or `cancelled` from any non-terminal state with required
  `cancel_reason`).
- Each transition stamps UTC time and, if on shift with location available,
  attaches coordinates (`location_points.source = 'visit_event'`).
- Overdue visits (`now() > scheduled_end` and not `completed`/`cancelled`)
  are highlighted on the manager board and map.

### 4.7 Manager team board & map

- Unified **Team Board** with toggleable List + Google Map view:
  - Staff card: name, shift state (`At HQ` / `In field` / `In visit` /
    `Scheduled` / `Completed` / `Absent`), last location + relative age,
    battery %, last ping status, mock-location badge, and device-health alert.
  - Filters: `All`, `On Shift`, `Late`, `Needs Attention` (stale location /
    revoked permission / mock flag / low battery), and `Area` (Cairo / Giza).
- **Staff Detail** screen: today's chronological timeline (check-in, HQ exit,
  pings, visit events, check-out), direct Ping button, and manual shift
  override dialog.

### 4.8 Notifications

- **Manager notifications:** HQ arrival, HQ departure, late / no check-in,
  ping failed / timed out, visit completed / cancelled, new-device sign-in,
  low-battery pause, mock-location detected, location permission revoked.
- **Staff notifications:** shift reminder, new or reassigned visit.
- All notifications are stored in the `notifications` table (in-app Inbox
  with unread badge and mark-read) in addition to FCM push delivery.

### 4.9 Attendance & reports

- Daily / date-range attendance sheet: employee, shift template, planned vs
  actual check-in/out times, check-in method (`geofence` / `manual` /
  `override`), late minutes, worked hours, status, override reason.
- One-tap **CSV export** (RFC 4180 compliant, shareable via Android share
  sheet or saved locally) for payroll processing elsewhere.
- Filterable **Audit Log** screen for pings, overrides, staff creation /
  deactivation, device changes, and CSV exports.

## 5. Architecture

### 5.1 One Flutter app, two roles

Build **one Flutter app** (Android first, `minSdk 24`, `targetSdk 35`) with
strict role-based routing after sign-in (`senior_manager` vs `staff`).

- **State & Architecture:** Clean modular feature-first architecture with
  Riverpod (`flutter_riverpod`) and an explicit Repository layer
  (`AuthRepository`, `TeamRepository`, `ShiftRepository`, `VisitRepository`,
  `LocationRepository`, `PingRepository`, `NotificationRepository`,
  `AuditRepository`).
- **Dual Repository Implementations:**
  - **Production (`Supabase*Repository`):** Connects directly to Supabase
    Auth, Postgres (via PostgREST + RPCs), Realtime, and Edge Functions.
  - **Demo Mode (`Demo*Repository`):** Optional offline Cairo & Giza seeded
    dataset (switchable when Supabase env vars are not provided or via
    `--dart-define=DEMO_MODE=true`) for stakeholder demos, pilot training,
    and deterministic UI testing.
- **Key Packages:**
  - `supabase_flutter` — Auth, Postgres, Realtime, Edge Functions.
  - `firebase_core`, `firebase_messaging` — FCM push & high-priority ping wake.
  - `flutter_map`, `latlong2` — OpenStreetMap interactive maps (owner decision
    2026-12-29: zero billing account or API key required, works out of the box
    with HQ 500 m geofence circles and GPS accuracy circles).
  - `geolocator` — High-accuracy & balanced GPS fixes, mock detection.
  - `flutter_foreground_task` — Android foreground service during shift with
    persistent notification (`"Work Tracker — On Shift"`).
  - `flutter_local_notifications` — Local alerts & shift notifications.
  - `battery_plus`, `connectivity_plus`, `shared_preferences`, `uuid` —
    Battery awareness, offline queue flushing, and device ID persistence.
  - `share_plus`, `path_provider` — Attendance CSV export & sharing.
- **OEM Battery Handling:** Built-in Android Device Reliability Checklist
  guiding staff through Location ("Allow all the time" after prominent
  disclosure), Notifications, Battery Optimization exemption, and OEM
  autostart tips (Xiaomi MIUI/HyperOS, Honor/Huawei, Samsung, Oppo/Realme).

### 5.2 Backend (decided: Supabase Free + FCM)

**Decision (2026-12-29): Supabase on the Free plan**, with Firebase Cloud
Messaging (FCM, free on every plan) used exclusively as the push transport
for Ping wake-ups and notifications.

- **Free-tier safeguards built into the implementation:**
  - `prune-old-locations` Edge Function / SQL function enforces the
    configurable retention window (default 90 days) to stay well under the
    500 MB database limit.
  - `create-staff-account` Edge Function uses the Admin API so onboarding
    does not hit Supabase Free's built-in SMTP email rate limit.
  - Attendance CSV export in-app serves as a simple operational backup;
    periodic `pg_dump` is documented in `README.md`.
  - Free projects pause after ~7 days of inactivity; daily shift traffic
    keeps it active (and `README.md` notes how to resume after long holidays).

### 5.3 Backend API & Edge Functions

| Endpoint / RPC | Caller | Responsibility |
|---|---|---|
| `Edge: create-staff-account` | Senior Manager | Creates Supabase Auth user (`email_confirm: true`), inserts `profiles` row, logs audit entry. |
| `Edge: ping-staff` | Senior Manager | Validates role, active shift, consent, 60 s rate limit; creates `ping_requests`; sends FCM v1 high-priority data push; logs audit. |
| `Edge: ping-all-on-shift` | Senior Manager | Fans out `ping-staff` logic for every currently active staff member in the team, returning per-staff status (`sent` / `rate_limited` / `no_token`). |
| `Edge: check-late-shifts` | Cron / Manager | Finds `scheduled` shifts past `planned_start + late_threshold_min`, marks `is_late`, notifies manager once; also expires pings older than 60 s to `no_response`. |
| `Edge: prune-old-locations` | Cron / Admin | Deletes `location_points` and `geofence_events` older than each team's `location_retention_days` (default 90 days). |
| `RPC: register_device` | Authenticated | Binds `device_id` & `fcm_token`; detects new device on staff accounts, logs audit & alerts manager. |
| `RPC: record_consent` | Staff | Persists `consent_at` and `consent_version`. |
| `RPC: process_geofence_event` | Staff | Validates shift window, accuracy ≤ radius, 5-min debounce, anti-spoofing; updates shift check-in / left HQ / check-out & notifies manager. |
| `RPC: manual_check_in` / `end_shift` | Staff | Verifies distance ≤ HQ radius & accuracy ≤ radius for check-in; ends shift & records worked hours on check-out. |
| `RPC: submit_ping_response` | Staff | Validates active shift, checks impossible travel & mock flag, inserts `location_points`, resolves `ping_requests`, updates `profiles.last_*`. |
| `RPC: submit_location_point` | Staff | Validates active shift & consent, checks impossible travel & mock flag, inserts periodic/visit point & updates `profiles.last_*`. |
| `RPC: override_shift` | Senior Manager | Applies manual check-in/out/absent override with mandatory reason & audit entry. |
| `RPC: update_visit_status` | Staff / Manager | Validates state transition, appends `status_history`, optionally records location stamp, notifies manager on completion/cancellation. |

### 5.4 Security & Row Level Security (RLS)

- All traffic over HTTPS; Supabase JWTs with refresh token rotation.
- **RLS enabled on every public table.** Role and `team_id` are never trusted
  from client payloads; policies use `SECURITY DEFINER` helpers
  (`public.auth_role()`, `public.auth_team_id()`).
- **Access matrix:**
  - `profiles`: Staff can read/update only limited non-privileged fields of
    their own row (via RPCs); Senior Manager can read/update staff in their
    own `team_id`.
  - `teams`, `hq_locations`, `shift_templates`: Readable by team members;
    writable only by `senior_manager` of that team.
  - `shifts`, `visits`: Staff read their own rows (and update via validated
    RPCs); Senior Manager full read/write within `team_id`.
  - `location_points`, `geofence_events`, `ping_requests`: Staff read only
    their own rows (powering Share History); inserts/updates go through
    validated RPCs that enforce active shift + consent; Senior Manager reads
    all rows for their team.
  - `notifications`: Users read and mark-read only their own rows; inserts
    performed by `SECURITY DEFINER` RPCs / Edge Functions.
  - `audit_log`: Append-only. Senior Manager can read their team's audit log;
    no authenticated user can `UPDATE` or `DELETE` rows.

## 6. Data Model (Postgres / Supabase)

- `teams` — `id`, `name`, `manager_id`, `late_threshold_min` (default 15),
  `checkin_window_before_min` (default 60), `hq_exit_checkout_window_min`
  (default 30), `default_periodic_tracking` (default false),
  `default_periodic_interval_min` (default 15), `low_battery_threshold_pct`
  (default 15), `location_retention_days` (default 90),
  `allow_visit_address_notes` (default true), `created_at`.
- `profiles` — `id` (FK `auth.users`), `team_id`, `name`, `phone`, `email`,
  `role` (`senior_manager` | `staff`), `active`, `device_id`,
  `device_updated_at`, `fcm_token`, `consent_at`, `consent_version`,
  `last_lat`, `last_lng`, `last_accuracy_m`, `last_location_at`,
  `last_battery_pct`, `last_is_mock`, `device_health` (jsonb), `created_at`.
- `hq_locations` — `id`, `team_id`, `name`, `lat`, `lng`, `radius_m`
  (default 500), `wifi_ssids` (`text[]`), `active`, `created_at`.
- `shift_templates` — `id`, `team_id`, `name`, `start_time`, `end_time`,
  `created_at`.
- `shifts` — `id`, `team_id`, `staff_id`, `template_id`, `shift_date`,
  `planned_start`, `planned_end`, `check_in_at`, `check_in_method`
  (`geofence` | `manual` | `override`), `left_hq_at`, `check_out_at`,
  `check_out_method` (`geofence` | `manual` | `override`), `status`
  (`scheduled` | `checked_in` | `on_shift` | `completed` | `absent` |
  `cancelled`), `is_late`, `late_minutes`, `periodic_tracking_enabled`,
  `periodic_interval_min`, `override_reason`, `override_by`, `created_at`.
- `visits` — `id`, `team_id`, `staff_id`, `patient_ref`, `area`,
  `address_note`, `scheduled_start`, `scheduled_end`, `priority`
  (`low` | `normal` | `high` | `urgent`), `status` (`assigned` | `en_route` |
  `arrived` | `in_visit` | `completed` | `cancelled`), `cancel_reason`,
  `status_history` (jsonb), `created_by`, `created_at`.
- `location_points` — `id`, `team_id`, `staff_id`, `shift_id`, `lat`, `lng`,
  `accuracy_m`, `battery_pct`, `source` (`ping` | `periodic` | `check_in` |
  `visit_event`), `is_mock`, `speed_kmh`, `impossible_travel`, `recorded_at`,
  `received_at`.
- `ping_requests` — `id`, `team_id`, `staff_id`, `requested_by`, `status`
  (`sent` | `answered` | `no_response` | `location_off` |
  `permission_denied` | `gps_timeout` | `outside_shift`), `location_point_id`,
  `error_detail`, `created_at`, `answered_at`.
- `geofence_events` — `id`, `team_id`, `staff_id`, `shift_id`, `hq_id`,
  `event` (`enter` | `exit`), `lat`, `lng`, `accuracy_m`, `wifi_matched`,
  `recorded_at`, `accepted`, `reject_reason`.
- `notifications` — `id`, `team_id`, `user_id`, `type`, `title`, `body`,
  `data` (jsonb), `read_at`, `created_at`.
- `audit_log` — `id`, `team_id`, `actor_id`, `action`, `target_type`,
  `target_id`, `details` (jsonb), `created_at`.

## 7. Key User Flows

1. **Morning check-in:** Staff arrives at HQ (within 500 m) during shift
   window → geofence ENTER accepted (accuracy ≤ 500 m, debounced 5 min) →
   shift becomes `checked_in` → manager receives `"‹name› arrived at HQ 07:52"`.
2. **Leaving for visits:** Staff exits HQ geofence → shift becomes `on_shift`,
   `left_hq_at` stamped → manager sees departure time and "In field" status.
3. **Ping:** Manager opens Team Board → taps Ping (or Ping All) → within
   seconds sees fresh pin, accuracy circle, battery %, and visit status; or
   an explicit failure reason alongside the last known location and its age.
4. **Visit:** Staff taps En route → Arrived → Start visit → Complete (or
   Cancel with reason); each step timestamps and optionally stamps location;
   manager board updates live.
5. **End of shift:** Staff exits/returns to HQ within checkout window or taps
   End Shift → attendance sheet records worked hours; foreground service and
   all location sharing stop immediately.
6. **Late/absent:** No check-in 15 min after `planned_start` → `is_late`
   flagged and manager notified → manager can Ping or apply manual override
   with an audit-logged reason.

## 8. Privacy, Consent & Limits

- Location collection (ping response, periodic points, visit stamps) happens
  **only during an active shift** and **only after recorded staff consent** —
  enforced on both client and server RPCs.
- Outside shift hours, the foreground service stops and any stray geofence
  event outside the shift window is discarded on-device and never uploaded.
- Staff can inspect their full **Location Share History** in-app.
- Retention: raw `location_points` and `geofence_events` are pruned after
  `location_retention_days` (default 90 days); attendance summaries in
  `shifts` remain for payroll records.
- Prominent in-app privacy notice in English (with space for an Arabic
  summary before pilot rollout) naming the data controller and contact.
- Comply with applicable Egyptian Personal Data Protection Law (Law No. 151
  of 2020); obtain written employment onboarding consent prior to rollout
  (legal review out of scope for engineering spec).

## 9. Anti-Spoofing & Reliability

- Flag Android mock locations (`position.isMocked`) on both client and server
  and surface a prominent "Mock GPS" warning badge on the Manager Board.
- Compute travel speed between consecutive `location_points` using Haversine
  distance; flag `impossible_travel = true` when speed exceeds 180 km/h (with
  minimum distance ≥ 1 km to avoid GPS jitter false positives).
- Require GPS accuracy ≤ geofence radius for check-in; optional HQ Wi-Fi
  SSID matching boosts confidence.
- Single active device per staff account; new-device sign-in alerts manager
  and signs out the previous device.
- Device health reporting (`location_enabled`, `permission_status`,
  `battery_opt_ignored`) surfaces issues as "Needs Attention" on the Manager
  Board instead of silent failures.
- Offline queue preserves original `recorded_at` timestamps for check-ins,
  visit transitions, and location points and syncs with backoff when online.

## 10. Platform Notes

- **Android first:** `minSdk 24` (Android 7.0+), `targetSdk 35` (Android 15),
  `compileSdk 35`.
- Declares `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`,
  `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`,
  `RECEIVE_BOOT_COMPLETED`, and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
- **Google Play compliance:** Prominent in-app background-location disclosure
  dialog shown before requesting "Allow all the time".
- **Distribution:** Supports both direct release APK (for rapid Cairo/Giza
  pilot rollout) and Google Play App Bundle (`.aab`) via Gradle & GitHub
  Actions CI.
- **iOS later:** Separate feasibility pass required for background geofencing
  and silent-push wake limits before promising iOS parity.

## 11. MVP Plan

- **Phase 0 — Foundations:** Repo, Supabase schema/RLS/Edge Functions, Flutter
  project, Google Maps setup, CI workflow, auth + single-device binding,
  consent & OEM checklist, staff management.
- **Phase 1 — Attendance core:** HQ 500 m geofence check-in/out + shift
  window guard + debounce, shift templates & roster, late detection job,
  manual verified check-in fallback, manager override, attendance sheet +
  CSV export.
- **Phase 2 — Ping & team board:** End-to-end Ping (single + Ping All) via
  Edge Function + FCM v1 + Realtime/polling, explicit failure states, audit
  log, Manager Team Board (list + Google Map), Staff Share History.
- **Phase 3 — Visits:** Visit assignment, status flow with timestamps and
  location stamps, overdue highlighting, and notifications inbox.
- **Phase 4 — Hardening & pilot:** Optional 15/30-min periodic tracking with
  low-battery pause (15%), anti-spoofing (mock GPS + impossible travel),
  offline queue with retry/backoff, and automated test suite.

## 12. Decisions Log

1. **Backend:** Supabase Free plan + FCM push (**Owner decision 2026-12-29**, §5.2).
2. **Maps:** OpenStreetMap (`flutter_map`) (**Owner decision 2026-12-29** —
   switched from Google Maps SDK to avoid Google Cloud billing card / API key
   requirements, §5.1).
3. **HQ radius:** **500 m** default, configurable per HQ (**Owner decision 2026-12-29**, §4.3).
4. **HQ exit rule:** *MVP default (configurable in Team Settings):* "left HQ"
   during shift; auto check-out if exit occurs within 30 min of `planned_end`
   (set window to `0` for "left HQ only").
5. **Periodic tracking default:** *MVP default (configurable):* **Off** by
   default; enable per team or per shift at 15 or 30 min intervals.
6. **Location retention period:** *MVP default (configurable):* **90 days**
   auto-pruned via `prune-old-locations`.
7. **Pilot distribution:** *MVP default:* Direct **APK** built by Gradle/CI
   for immediate pilot testing, with Play Store closed-testing `.aab` and
   prominent location disclosure already included.
8. **Shift patterns:** *MVP default (editable in-app):* Morning (08:00–16:00),
   Evening (16:00–00:00), Night (00:00–08:00); manager configures real Cairo
   & Giza shifts and HQ coordinates in Settings.
9. **Visit addresses:** *MVP default (configurable):* Area + optional
   `address_note` gated by `allow_visit_address_notes` toggle (can be turned
   off for strict area-only mode; UI prohibits patient names/clinical data).

## 13. Acceptance Criteria (MVP)

- A staff phone entering the 500 m HQ geofence during the shift window creates
  a check-in and a manager notification within 2 minutes, in ≥ 95% of pilot
  arrivals, without opening the app.
- Manager Ping returns a fresh location (≤ 60 s old, accuracy shown) or an
  explicit failure reason within 60 s, in ≥ 95% of attempts with the phone on
  and online.
- No location is collected or uploaded outside shift hours (enforced on device
  and rejected server-side by Postgres RPCs).
- Attendance sheet matches geofence/manual/override events and exports clean
  RFC 4180 CSV.
- Battery impact during a shift with ping-only mode is negligible (< 3%
  attributable drain); with 15-min periodic tracking, < 8%.
- Staff can view their full location share history; manager actions (ping,
  override, account changes, exports) appear in the append-only audit log.
- Mock-location attempts and impossible travel (> 180 km/h) are flagged on
  the manager board.
