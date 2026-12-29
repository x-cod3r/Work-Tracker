# Work Tracker — Project Spec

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
  location, but only while the employee is on shift.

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
   arrived at HQ". Leaving the geofence can record check-out or "left HQ".
3. **Optional periodic tracking** — during a shift only, the staff app may
   send a location point every N minutes (configurable, e.g. 15–30 min) so
   the manager has a rough trail without heavy battery cost. This is off by
   default and can be enabled per team/shift.

## 2. Goals

- Replace the fixed fingerprint device with phone-based attendance that works
  for mobile staff.
- Let the Senior Manager confirm, at any moment, that a staff member is on
  shift and see where they are.
- Record HQ arrival/departure automatically every morning.
- Track home-visit status (assigned → en route → arrived → in visit → done).
- Keep battery use low and respect staff privacy outside shifts.

### Non-goals (MVP)

- Payroll calculation (attendance export only; payroll is a later phase).
- Route optimization or dispatch automation.
- Patient medical records. Visits carry only operational data (area, time,
  status), never clinical details.
- iOS release in the first milestone (Android first; see §10).

## 3. Roles

### Senior Manager

- Manages staff accounts (invite, deactivate), teams, and HQ locations.
- Creates and edits shifts; assigns staff to shifts.
- Creates home visits and assigns them to staff.
- Sees a live team board: who is on shift, last known location and its age,
  current visit status.
- Sends a Ping to one staff member or to everyone on shift.
- Receives notifications: HQ arrival/departure, shift start/end, missed
  check-in, ping failures (phone off / no GPS / app killed).
- Views attendance history and exports it (CSV).

### Staff (field employee)

- Signs in with an account created/invited by the manager.
- Sees today's shift and assigned visits.
- Starts/ends shift manually as a fallback if geofence fails.
- Updates visit status: En route, Arrived, Start visit, Complete, Cancelled
  (with reason).
- Responds automatically to manager Pings while on shift (no action needed;
  the app shows a subtle "location shared" indicator and a log the employee
  can review).
- Sees exactly what is shared and when; can review their own location-share
  history.

### Admin (optional, later)

- Multiple managers/branches, roles and permissions. The MVP assumes one
  Senior Manager and one HQ, but the data model must not hard-code that.

## 4. Features

### 4.1 Authentication & onboarding

- Manager creates staff accounts (phone number or email + temporary password,
  or invite link/code).
- One active device per staff account; signing in on a new device signs out
  the old one and notifies the manager (anti account-sharing).
- Staff consent screen on first run: what is collected, when (shift only),
  who sees it, and how to review it. Consent is recorded with timestamp and
  app version.

### 4.2 Shifts

- Shift templates (e.g. Morning 08:00–16:00, Evening 16:00–00:00, Night) and
  a weekly roster per employee.
- Shift states: Scheduled → Checked in (at HQ) → On shift → Checked out →
  Completed; plus Absent / Late flags.
- Late detection: no HQ check-in within X minutes of shift start → notify
  manager.
- Manual override by manager with a required reason (audit-logged).

### 4.3 HQ geofence check-in/out

- Manager defines HQ location(s): name, latitude/longitude, radius.
  **Decided: the HQ geofence radius is 500 m** (owner decision, 2026-12-29).
  It stays configurable in settings, but 500 m is the configured value for
  the real HQ and the default for new HQ locations.
- Staff app registers a geofence for HQ. On ENTER during the shift window
  (e.g. from 60 min before shift start to shift end): record check-in with
  timestamp and GPS accuracy; notify manager "‹name› arrived at HQ".
- On EXIT after check-in: record "left HQ" (start of field work) or check-out
  if it is near shift end; exact rule is a product decision (§12).
- Debounce: ignore flapping enter/exit events within 5 minutes; require the
  fix accuracy to be better than the radius before accepting an event.
- Fallback: manual "Check in" button that only works inside the radius
  (verified by a fresh GPS fix), plus manager override.

### 4.4 Ping (on-demand location)

- Manager taps Ping on a staff card (or "Ping all on shift").
- Backend sends a high-priority push (FCM data message) to the staff phone.
- Staff app wakes, takes a fresh GPS fix (target accuracy ≤ 50 m, timeout
  30 s, fall back to last known with its age clearly labelled), and uploads:
  coordinates, accuracy, timestamp, battery level, whether the app is in
  foreground, and mock-location flag.
- Manager sees the result on the map within seconds, with "updated just now"
  and the accuracy circle.
- Failure states are explicit: No response (phone off/offline/app killed),
  Location off, Permission denied, GPS timeout. The manager sees the last
  known location and how old it is instead of a blank.
- Rate limit: e.g. max 1 ping per staff member per minute; every ping is
  audit-logged (who pinged whom, when, result).

### 4.5 Optional periodic tracking (battery-aware)

- Off by default. When enabled for a shift, the staff app sends a point every
  15 or 30 minutes **only while on shift**, using significant-change /
  balanced-power location updates rather than continuous GPS.
- Battery strategy:
  - No tracking at all outside shift hours; geofence monitoring is the only
    always-on piece and it is OS-managed (low power).
  - Prefer fused location provider with balanced accuracy; request high
    accuracy only for Ping and check-in verification.
  - Batch uploads; retry with backoff; queue points offline and sync later.
  - Stop periodic updates when battery is below a threshold (e.g. 15%) and
    tell the manager "tracking paused, low battery".
- The manager board shows the trail for the current shift only by default;
  history retention is configurable (§8).

### 4.6 Home visits

- Visit fields: patient reference code (no medical data), area/district,
  address note, scheduled window, assigned staff, priority, status.
- Status flow: Assigned → En route → Arrived → In visit → Completed /
  Cancelled (reason required).
- Each status change stamps time and (optionally) location, so the manager
  can verify arrival at the visit area.
- Manager sees visits on the map and a list sorted by time; overdue visits
  are highlighted.

### 4.7 Manager team board & map

- List + map of staff on shift: name, shift, status (At HQ / En route / In
  visit / Idle), last location + age, battery, last ping result.
- Filters: on shift now, late, no recent location, by area (Cairo/Giza).
- Staff detail: today's timeline (check-in, pings, visit events, check-out).

### 4.8 Notifications

- Manager: HQ arrival/departure, late/no check-in, ping failed, visit
  completed/cancelled, staff signed in on a new device, location permission
  revoked.
- Staff: shift reminder, new/changed visit assignment, manager message
  (later phase).
- All notifications are also stored in an in-app inbox (push can be missed).

### 4.9 Attendance & reports

- Daily attendance sheet: employee, shift, check-in time/method (geofence /
  manual / manager override), check-out, late minutes, worked hours.
- CSV export for payroll processing elsewhere.
- Audit log for overrides, pings, and account changes.

## 5. Architecture

### 5.1 One app, two roles (recommended)

Build **one Flutter app** with role-based UI: after sign-in, a Senior Manager
sees the manager experience and staff see the staff experience. This is
simpler to build, test, and distribute than two separate apps, and the
"Mother app / small app" behaviour is preserved through roles and server-side
permissions. If branding or store listing later requires two apps, the same
codebase can produce two flavors.

- **Client:** Flutter (Android first). Key packages (or equivalents):
  `geolocator` (GPS + permissions), `geofence` support via
  `geofence_service` or platform APIs, `firebase_messaging` (push + ping
  wake-up), `flutter_local_notifications`, maps via **Google Maps SDK**
  (`google_maps_flutter`) — decided by the owner (2026-12-29). Native
  Android/iOS map loads are unlimited free, but a Google Cloud project with
  billing enabled and a restricted API key is still required, and paid SKUs
  (Places, Geocoding, Routes, Dynamic Maps via map ID) must be avoided or
  quota-capped so the bill stays at zero.
- **Background work:** Android foreground service during shift for reliable
  ping response and periodic points, with a persistent notification
  ("Work Tracker is active for your shift") — required by Android and good
  for transparency. Handle OEM battery killers (Xiaomi/Honor/etc.) with an
  in-app setup checklist: battery optimization exemption, autostart, location
  permission "Allow all the time" for geofence reliability.

### 5.2 Backend (decided: Supabase free tier + FCM)

**Decision (2026-12-29): Supabase on the Free plan**, with Firebase Cloud
Messaging (FCM, free on every plan) used only as the push transport for
Ping wake-ups and notifications. The owner asked for whichever of Firebase /
Supabase is free; both have free tiers, but only Supabase's free tier covers
everything this app needs server-side:

- **Firebase Spark (free) gap:** Cloud Functions and phone/SMS sign-in are
  not available on Spark. Ping dispatch needs trusted server code to send
  FCM messages (the FCM service-account credential can never ship inside the
  app), and late-check/notification jobs need scheduled server code. On
  Firebase that forces the pay-as-you-go Blaze plan from day one.
- **Supabase Free includes:** Postgres database (500 MB per project),
  Supabase Auth (50,000 monthly active users), Realtime (200 peak
  connections, 2 million messages/month), Edge Functions (500,000
  invocations/month) for Ping dispatch and scheduled checks, 5 GB egress
  (+5 GB cached), 1 GB file storage, unlimited API requests, up to
  2 active projects. SQL + Row Level Security also make attendance
  reporting/CSV export straightforward.
- **Known free-tier limits to design around:**
  - Free projects **pause after ~1 week of low activity**. Daily shift use
    keeps the project active; during long holidays the manager may need to
    resume it from the Supabase dashboard. A paused project stops auth,
    database, and realtime until resumed.
  - **No automatic backups** on Free — schedule a manual/export backup of
    attendance data (e.g. weekly CSV/`pg_dump`) as an operational routine.
  - 500 MB database: location points are small, but enforce the retention
    policy (§8, default 90 days) and prune old points so the database does
    not hit the read-only cutoff.
  - Built-in auth email is rate-limited and meant for team members; use
    manager-created accounts / invite codes, or configure custom SMTP if
    email sign-up is ever opened.
- **When to upgrade:** move to Supabase Pro (~$25/month) when any of these
  bite: project pausing becomes a risk (long idle periods), database
  approaches 500 MB despite pruning, backups/point-in-time recovery are
  required, realtime connections exceed ~200 (large team), or egress/Edge
  Function invocations exceed the free caps. For a small team (tens of
  staff, ping-on-demand, optional 15–30 min periodic points) the free tier
  is expected to be sufficient.
- Keep business rules behind a thin API/repository layer in the app so the
  backend can still be swapped later if scale or data-residency demands it.

For reference, Firebase Spark free quotas (checked Dec 2026) are: Firestore
1 GiB stored, 50,000 reads/day, 20,000 writes/day, 20,000 deletes/day,
10 GiB egress/month; Auth 50,000 MAU; FCM free; no Cloud Functions, no
Cloud Storage, no phone sign-in. A custom backend (Node/NestJS or Laravel +
Postgres + Redis) remains a later option only if data-residency or scale
demands it.

### 5.3 Ping flow (technical)

1. Manager app calls backend `POST /ping {staff_id}`.
2. Backend checks permission + rate limit, creates a `ping_requests` row
   (status: sent), and sends an FCM high-priority data message.
3. Staff app (foreground service / background handler) receives it, gets a
   GPS fix, and posts the result to the backend with the ping id.
4. Backend updates the ping row and the staff member's `last_location`;
   manager app receives the update via realtime subscription (or polls the
   ping status for up to 60 s as fallback).
5. If no response in 60 s, ping is marked `no_response` and the manager is
   notified with the last known location and its age.

### 5.4 Security

- All traffic over HTTPS; tokens short-lived with refresh rotation.
- Server-side authorization on every read/write: staff can only read/write
  their own data; only managers can ping, override attendance, or see other
  staff locations. Never trust role flags from the client.
- Location data encrypted at rest by the platform; restrict dashboard/DB
  access to named admins.
- Audit log: pings, overrides, role changes, exports.

## 6. Data model (initial)

- `users` — id, name, phone, email, role (senior_manager | staff), team_id,
  active, device_id, fcm_token, consent_at, created_at.
- `teams` — id, name, manager_id.
- `hq_locations` — id, team_id, name, lat, lng, radius_m, active.
- `shift_templates` — id, team_id, name, start_time, end_time.
- `shifts` — id, staff_id, template_id, date, planned_start, planned_end,
  check_in_at, check_in_method, check_out_at, check_out_method, status,
  late_minutes, override_reason, override_by.
- `visits` — id, staff_id, patient_ref, area, address_note, scheduled_start,
  scheduled_end, priority, status, status_history (json), created_by.
- `location_points` — id, staff_id, shift_id, lat, lng, accuracy_m,
  battery_pct, source (ping | periodic | check_in | visit_event), is_mock,
  recorded_at, received_at.
- `ping_requests` — id, staff_id, requested_by, status
  (sent | answered | no_response | location_off | permission_denied |
  gps_timeout), location_point_id, created_at, answered_at.
- `geofence_events` — id, staff_id, hq_id, event (enter | exit), lat, lng,
  accuracy_m, recorded_at, accepted (bool), reject_reason.
- `notifications` — id, user_id, type, title, body, data (json), read_at,
  created_at.
- `audit_log` — id, actor_id, action, target_type, target_id, details (json),
  created_at.

## 7. Key user flows

1. **Morning check-in:** Staff arrives at HQ → phone enters geofence → app
   records check-in → manager gets "‹name› arrived at HQ 07:52" → staff
   status becomes "At HQ".
2. **Leaving for visits:** Staff exits HQ geofence → status "In field";
   manager sees departure time.
3. **Ping:** Manager opens team board → taps Ping on a staff card → within
   seconds sees fresh location, accuracy, battery, and current visit status;
   or a clear failure reason with last known location.
4. **Visit:** Staff taps En route → Arrived → Start visit → Complete; each
   step timestamps and optionally stamps location; manager board updates
   live.
5. **End of shift:** Staff returns to HQ (geofence check-out) or taps End
   shift; attendance sheet shows worked hours; tracking stops completely.
6. **Late/absent:** No check-in 15 min after shift start → manager notified;
   manager can ping the employee or mark absent/override with reason.

## 8. Privacy, consent & limits

- Tracking (ping response, periodic points, visit stamps) happens **only
  during a scheduled shift** and only after recorded staff consent.
- Outside shift hours the app does not collect location. The HQ geofence is
  monitored only around shift windows where the OS allows; any geofence event
  outside the window is discarded on-device and never uploaded.
- Staff can see their own share history: every ping and point that was sent,
  when, and to whom.
- Retention: raw location points kept for a configurable period (default
  90 days), then deleted; attendance summaries kept longer for payroll.
- Clear in-app privacy notice in English (and Arabic summary if staff need
  it), naming the data controller and contact.
- Comply with applicable Egyptian data-protection law; get staff written
  consent as part of employment onboarding. (Legal review is out of scope for
  this spec but required before rollout.)

## 9. Anti-spoofing & reliability

- Reject/flag mock locations (`isMock` from Android) and impossible travel
  (speed between consecutive points above a threshold).
- Check-in requires GPS accuracy better than the geofence radius; Wi-Fi
  SSID/BSSID of HQ can be used as a second factor where available.
- One device per account; new-device sign-in alerts the manager.
- Detect and report: location services off, permission downgraded, app
  force-stopped, battery optimization killing the app. Surface these on the
  manager board as "needs attention" instead of silent failure.
- Offline queue: check-ins, visit events, and points are stored locally and
  synced when connectivity returns, with original timestamps preserved.

## 10. Platform notes

- **Android first** (staff phones are Android). Minimum Android version and
  target SDK to be confirmed at build time; request "Allow all the time"
  location only with a clear in-app explanation, or design geofence to work
  with "while in use" + foreground service during shift if policy requires.
- **iOS later:** geofencing and background location are more restricted;
  ping wake-up relies on silent push with stricter limits. Plan a separate
  feasibility pass before promising iOS parity.
- Distribution: Google Play (closed/internal testing first) or direct APK for
  the pilot team. Note Play policy on background location: a declaration and
  a prominent in-app disclosure are required.

## 11. MVP plan

### Phase 0 — Foundations (setup)
- Repo, Flutter project, Supabase project (Free plan) + FCM setup,
  Google Maps API key (restricted, billing-enabled project), CI build,
  design basics (English UI), auth + roles, staff management.

### Phase 1 — Attendance core
- HQ geofence check-in/out + manager notifications.
- Shifts/roster, late detection, manual check-in fallback, manager override.
- Daily attendance sheet + CSV export.

### Phase 2 — Ping & team board
- Ping flow end-to-end with failure states and audit log.
- Manager map/list board with last location, status, battery.
- Staff share-history screen.

### Phase 3 — Visits
- Visit assignment and status flow with timestamps/location stamps.
- Overdue highlighting and visit notifications.

### Phase 4 — Hardening & pilot
- Optional periodic tracking with battery controls.
- Anti-spoofing flags, offline queue polish, OEM battery setup checklist.
- Pilot with one team for 2 weeks; measure check-in success rate, ping
  response time/success, battery impact, and false late alerts.

### Later
- Payroll integration, multiple branches/managers, Arabic locale, iOS,
  route planning, in-app messaging.

## 12. Open decisions (need owner input)

1. ~~Backend: Firebase vs Supabase vs custom~~ — **Decided 2026-12-29:
   Supabase Free plan + FCM push (§5.2).**
2. ~~Maps: Google Maps vs OpenStreetMap~~ — **Decided 2026-12-29:
   Google Maps SDK (§5.1).**
3. HQ exit rule: "left HQ" only, or check-out when near shift end (§4.3).
4. Periodic tracking default: off, or on every 15/30 min during shift (§4.5).
5. Location retention period (default proposed: 90 days).
6. Distribution: Play Store closed testing vs direct APK for pilot.
7. Shift patterns to configure for the real team. (HQ radius decided
   2026-12-29: **500 m**, §4.3.)
8. Whether visit addresses may be stored in the app, or area-only references
   for patient privacy.

## 13. Acceptance criteria (MVP)

- A staff phone entering the HQ geofence during the shift window creates a
  check-in and a manager notification within 2 minutes, in ≥ 95% of pilot
  arrivals, without opening the app.
- Manager Ping returns a fresh location (≤ 60 s old, accuracy shown) or a
  clear failure reason within 60 s, in ≥ 95% of attempts with the phone on
  and online.
- No location is collected or uploaded outside shift hours (verified by
  inspecting server data during pilot).
- Attendance sheet matches geofence/manual events and exports to CSV.
- Battery impact during a shift with ping-only mode is negligible
  (< 3% attributable drain); with 15-min periodic tracking, < 8%.
- Staff can view their own share history; manager actions (ping, override)
  appear in the audit log.
- Mock-location attempts are flagged on the manager board.
