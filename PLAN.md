# Work Tracker — Technical Implementation Plan

## 1. Repository Layout

```text
Work-Tracker/
├── project.md                           # Revised functional & technical spec (v1.1)
├── PLAN.md                              # This implementation plan
├── README.md                            # Setup, Supabase/Firebase/Maps config & build guide
├── .github/workflows/ci.yml             # Flutter analyze, test, Android APK build, SQL/Edge check
├── supabase/
│   ├── config.toml                      # Local Supabase CLI project configuration
│   ├── seed.sql                         # Sample Cairo & Giza team, HQ, templates, shifts, visits
│   ├── migrations/
│   │   ├── 202612290001_initial_schema.sql      # Tables, enums, indexes, constraints
│   │   ├── 202612290002_rls_policies.sql        # SECURITY DEFINER helpers & strict RLS policies
│   │   └── 202612290003_rpcs_and_triggers.sql   # Shift, geofence, ping, visit, device & anti-spoof RPCs
│   └── functions/
│       ├── _shared/
│       │   ├── cors.ts                  # Standard CORS headers for Edge Functions
│       │   ├── supabase.ts              # Service-role & caller-auth Supabase clients
│       │   └── fcm.ts                   # FCM HTTP v1 OAuth2 JWT signer & high-priority sender
│       ├── create-staff-account/index.ts # Manager staff onboarding via Admin API
│       ├── ping-staff/index.ts          # Single-staff rate-limited Ping dispatch
│       ├── ping-all-on-shift/index.ts   # Bulk Ping for all active on-shift staff
│       ├── check-late-shifts/index.ts   # Late check-in detector & 60s ping timeout expiration
│       └── prune-old-locations/index.ts # Per-team retention pruning (default 90 days)
└── app/                                 # Flutter Android-first application
    ├── pubspec.yaml
    ├── analysis_options.yaml
    ├── android/                         # Android 15 (targetSdk 35, minSdk 24), Maps, Foreground Service
    ├── lib/
    │   ├── main.dart                    # App bootstrap (Supabase, Firebase, ForegroundTask, Riverpod)
    │   ├── app.dart                     # Material 3 theme & role-based shell router
    │   ├── core/
    │   │   ├── config/app_config.dart   # Env / --dart-define config & Demo Mode toggle
    │   │   ├── theme/app_theme.dart     # Clinical-operations visual design system
    │   │   ├── utils/
    │   │   │   ├── geo_utils.dart       # Haversine distance, speed, impossible travel, accuracy check
    │   │   │   ├── csv_exporter.dart    # RFC 4180 attendance CSV generator & share helper
    │   │   │   └── time_utils.dart      # Relative ages, shift windows, Cairo time formatting
    │   │   └── services/
    │   │       ├── device_service.dart  # Persistent device_id, battery %, connectivity, health
    │   │       ├── location_service.dart        # Geolocator wrapper, mock detection, HQ verification
    │   │       ├── geofence_monitor_service.dart# 500m HQ geofence, 5-min debounce, shift-window guard
    │   │       ├── shift_foreground_service.dart# Android foreground service + periodic timer + low-battery pause
    │   │       ├── push_service.dart            # FCM token sync, high-priority Ping wake handler, local notifications
    │   │       └── offline_queue_service.dart   # Persistent local queue with exponential backoff sync
    │   ├── domain/
    │   │   ├── models/                  # Immutable Dart models for every DB entity & enum
    │   │   └── repositories/            # Abstract repository interfaces (backend-swappable)
    │   ├── data/
    │   │   ├── supabase/                # Production Supabase + Edge Function repositories
    │   │   └── demo/                    # Seeded Cairo & Giza offline demo repository
    │   ├── providers/                   # Riverpod providers & controllers (auth, team, shifts, visits, pings, etc.)
    │   └── features/
    │       ├── auth/                    # Sign-in, single-device kick notice, Demo Mode switcher
    │       ├── onboarding/              # Mandatory privacy consent screen & OEM battery/permission checklist
    │       ├── manager/
    │       │   ├── manager_shell.dart   # Bottom navigation shell (Board, Shifts, Visits, Attendance, More)
    │       │   ├── team_board_screen.dart       # Live team list + Google Map + filters + Ping / Ping All
    │       │   ├── staff_detail_screen.dart     # Timeline, device health, anti-spoofing, Ping, Override
    │       │   ├── shifts_screen.dart           # Shift templates, schedule roster, create/override shifts
    │       │   ├── visits_screen.dart           # Visit list + overdue badges + assign/create visit
    │       │   ├── attendance_screen.dart       # Daily/range attendance table + CSV export
    │       │   ├── staff_management_screen.dart # Create/invite staff, deactivate, device reset
    │       │   ├── settings_screen.dart         # HQ 500m geofence editor & team policy toggles
    │       │   └── audit_log_screen.dart        # Append-only filterable audit log
    │       ├── staff/
    │       │   ├── staff_shell.dart     # Bottom navigation shell (Shift, Visits, History, Alerts)
    │       │   ├── staff_shift_screen.dart      # Today's shift, HQ distance/geofence status, Check-in/End Shift, Device Health
    │       │   ├── staff_visits_screen.dart     # Assigned visits + En route / Arrived / Start / Complete / Cancel
    │       │   └── share_history_screen.dart    # Full transparency log of shared points & pings
    │       └── notifications/
    │           └── notifications_screen.dart    # Shared in-app notification inbox with unread state
    └── test/
        ├── unit/                        # Geo/anti-spoofing, geofence debounce/window, CSV, offline queue tests
        └── widget/                      # Auth, consent, manager team board, ping, attendance, staff shift/visit tests
```

## 2. Backend Design (Supabase Free + FCM)

### 2.1 Schema & Integrity
- **`202612290001_initial_schema.sql`**:
  - Custom Postgres enums for roles, shift states, check-in methods, visit statuses, priorities, location sources, ping statuses, and geofence events.
  - All 11 tables (`teams`, `profiles`, `hq_locations`, `shift_templates`, `shifts`, `visits`, `location_points`, `ping_requests`, `geofence_events`, `notifications`, `audit_log`) with foreign keys, check constraints (e.g. `radius_m >= 50`, `accuracy_m >= 0`), and composite indexes optimized for team board, shift windows, ping rate-limiting, and retention pruning.
  - Realtime publication enabled on `profiles`, `shifts`, `visits`, `ping_requests`, and `notifications`.

### 2.2 Security & RLS
- **`202612290002_rls_policies.sql`**:
  - `SECURITY DEFINER` helpers `public.auth_role()` and `public.auth_team_id()` with locked `search_path = public` so RLS policies cannot be spoofed via JWT user metadata or hit infinite recursion on `profiles`.
  - Strict team isolation across all tables.
  - Staff can only read their own rows in `shifts`, `visits`, `location_points`, `geofence_events`, `ping_requests`, and `notifications`.
  - `audit_log` has `SELECT` for team `senior_manager` only and zero `INSERT`/`UPDATE`/`DELETE` policies for authenticated clients (only `SECURITY DEFINER` RPCs / service role write to it).

### 2.3 Business Logic RPCs
- **`202612290003_rpcs_and_triggers.sql`**:
  - `haversine_distance_m(lat1, lng1, lat2, lng2)` SQL utility for accurate distance & impossible-travel speed checks (> 180 km/h over ≥ 1 km).
  - `register_device(p_device_id, p_fcm_token)`: enforces single-device policy; if a staff member's `device_id` changes, creates a `new_device_signin` notification for the manager and logs to `audit_log`.
  - `record_consent(p_consent_version)`: timestamps staff consent.
  - `update_device_health(p_health jsonb)`: updates permission/location/battery-exemption health and alerts manager if location permission is revoked while on shift.
  - `process_geofence_event(...)`: verifies active shift window (`planned_start - checkin_window_before_min` to `planned_end + 60m`), accuracy ≤ `hq.radius_m`, 5-minute debounce, handles ENTER (check-in + late calc + manager notification) and EXIT (left HQ or end-of-shift checkout if within `hq_exit_checkout_window_min`).
  - `manual_check_in(...)` & `end_shift(...)`: GPS-verified fallback inside HQ radius and manual shift completion.
  - `submit_ping_response(...)` & `submit_location_point(...)`: **server-side privacy gate** rejecting any upload if the staff member has no active shift (`checked_in`/`on_shift`) or missing consent; computes speed & impossible-travel flag; notifies manager on mock GPS or impossible travel.
  - `override_shift(...)`: manager-only override with mandatory non-empty reason + audit log.
  - `update_visit_status(...)`: validates transitions, requires `cancel_reason` when cancelling, stamps optional location (only if on shift), appends `status_history`, notifies manager on completion/cancellation.
  - `expire_stale_pings()`: marks pings in `sent` status older than 60 s as `no_response` and notifies manager.

### 2.4 Edge Functions (Deno / TypeScript)
- `_shared/fcm.ts`: Generates Google OAuth2 access token from `FCM_SERVICE_ACCOUNT_JSON` using Web Crypto `RSASSA-PKCS1-v1_5` SHA-256 and calls `https://fcm.googleapis.com/v1/projects/<project_id>/messages:send` with `android.priority = "HIGH"` and data-only payload for reliable background wake-up.
- `create-staff-account`: Senior Manager authenticated endpoint; uses Supabase Admin API to create a pre-confirmed user + profile + audit log.
- `ping-staff`: Validates Senior Manager role, team match, active shift, consent, and 60-second rate limit; creates `ping_requests` row, sends FCM high-priority data push, writes `audit_log`.
- `ping-all-on-shift`: Bulk dispatches pings to all active staff in the manager's team while honoring per-staff rate limits.
- `check-late-shifts`: Marks late `scheduled` shifts past `late_threshold_min`, notifies manager once per shift, and invokes `expire_stale_pings()`.
- `prune-old-locations`: Deletes `location_points` and `geofence_events` older than each team's `location_retention_days`.

## 3. Flutter Application Architecture

### 3.1 Clean Layered Design
- **Domain layer (`lib/domain/`)**: Pure Dart models and abstract repository contracts with zero Supabase/Firebase imports.
- **Data layer (`lib/data/`)**:
  - `supabase/`: Full production repositories calling Supabase Auth, PostgREST, Realtime streams, RPCs, and Edge Functions.
  - `demo/`: Realistic Cairo & Giza dataset (Maadi HQ, Nasr City, Dokki, Zamalek, Mohandessin, Sheikh Zayed visits, 6 staff members with varied states including At HQ, In field, Late, Low Battery, Mock GPS alert) supporting full interactive testing of every flow (Ping, Ping All, HQ Geofence Check-in/Exit simulation, Shift Override, Visit transitions, Staff Creation, CSV export, Share History, Audit Log) even without cloud keys.
- **Core services (`lib/core/services/`)**:
  - `GeoUtils`: Haversine distance, speed computation, impossible-travel detector (> 180 km/h & ≥ 1 km), geofence accuracy check.
  - `GeofenceMonitorService`: Evaluates enter/exit against active HQ locations (default 500 m), applies 5-minute debounce, rejects accuracy > radius, and strictly discards events outside the shift window on-device.
  - `ShiftForegroundService`: Manages Android foreground shift notification, periodic balanced-power tracking timer (15/30 min when enabled), automatic pause at ≤ 15% battery with manager notification, and instant teardown when shift ends.
  - `OfflineQueueService`: Persists offline actions/points in `SharedPreferences` JSON queue with original `recorded_at` timestamps and flushes automatically when connectivity is restored with exponential backoff.
  - `PushService`: Syncs FCM token, handles high-priority `type=ping` wake messages (acquiring fresh ≤ 50 m GPS fix within 30 s or reporting explicit `location_off` / `permission_denied` / `gps_timeout` / `outside_shift`), and renders local notifications.

### 3.2 User Experience & Visual Design
- Material 3 design system tailored for clinical/home-care field operations: clean deep-teal primary (`#0F766E`), crisp neutral slate surfaces, clear high-contrast status pills (At HQ, In Field, Late, Mock GPS, Low Battery, Overdue), spacious touch targets for field staff on Android phones, and responsive layouts.
- **Manager Map**: Uses `google_maps_flutter` on Android when `GOOGLE_MAPS_API_KEY` is configured, with a graceful interactive Cairo & Giza fallback canvas when no Maps key is supplied (or during widget tests) so the Team Board map tab never crashes.

## 4. Verification & CI Strategy

1. **Unit tests (`app/test/unit/`)**:
   - `GeoUtils` distance, impossible-travel threshold, accuracy check.
   - `GeofenceMonitorService` 500 m radius, 5-minute debounce, shift-window strict filtering, exit checkout window logic.
   - `CsvExporter` RFC 4180 escaping and worked-hours formatting.
   - `OfflineQueueService` enqueue, timestamp preservation, retry backoff, and flush.
2. **Widget & integration tests (`app/test/widget/`)**:
   - Login flow & role routing (Manager vs Staff).
   - First-run Privacy Consent gate before staff dashboard access.
   - Manager Team Board filtering, Ping & Ping All flows, Staff Detail timeline, Shift Override with required reason, Attendance CSV generation, Audit Log verification.
   - Staff Shift check-in/out, Visit progression (`assigned` → `en_route` → `arrived` → `in_visit` → `completed`), Cancel with reason, and Share History transparency view.
3. **Static analysis & Android Build**:
   - `flutter analyze` (zero errors/warnings).
   - `flutter test` (100% pass).
   - `flutter build apk --debug` (and release APK configuration verification) via Android SDK 35.
   - GitHub Actions workflow `.github/workflows/ci.yml` automating all checks on push/PR.
