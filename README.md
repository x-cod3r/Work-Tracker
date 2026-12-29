# Work Tracker

Shift-attendance, HQ 500 m geofence check-in, on-demand Ping, and home-visit operations app for field home-care teams in **Cairo & Giza**.

- **Specification:** [`project.md`](project.md) (v1.1)
- **Implementation Plan:** [`PLAN.md`](PLAN.md)
- **Backend:** Supabase Free tier (Postgres + Auth + Realtime + Edge Functions) + Firebase Cloud Messaging (FCM v1 push)
- **Client:** Flutter (Android first, `minSdk 24`, `targetSdk 35`) with Google Maps SDK

---

## Features Implemented

### Senior Manager
- **Live Team Board & Google Map:** List and map toggle, Cairo/Giza/Late/On-Shift/Needs-Attention filters, battery %, location age, accuracy circle, mock-GPS & impossible-travel alerts.
- **On-Demand Ping & Bulk Ping All:** 60-second per-staff rate limit, explicit failure states (`no_response`, `location_off`, `permission_denied`, `gps_timeout`, `outside_shift`), audit logged.
- **Shifts & Attendance:** Shift templates, roster assignment, per-shift optional 15/30-min periodic tracking, manual overrides with mandatory audit reason, RFC 4180 **CSV export**.
- **Home Visits:** Operational patient reference codes (no medical data), Cairo/Giza area, overdue highlighting, full timestamped status history.
- **Staff Accounts & Settings:** Create staff accounts without hitting Supabase SMTP limits (`create-staff-account`), deactivate accounts, reset device bindings, configure HQ 500 m geofence & team policies, append-only Audit Log.

### Field Staff
- **Mandatory First-Run Privacy Consent:** Recorded with timestamp and policy version before any location permission is requested.
- **Android Reliability & OEM Battery Checklist:** Play-compliant background location disclosure dialog + Xiaomi/Honor/Samsung/OPPO setup guides.
- **HQ 500 m Geofence & Manual Check-In Fallback:** Strict on-device & server-side shift-window guard, 5-minute debounce, accuracy ≤ radius verification, and End Shift instant stop.
- **Home Visits & Offline Queue:** One-tap progression (`En Route` → `Arrived` → `In Visit` → `Complete`, or `Cancel` with reason) with GPS stamping and offline timestamp-preserving sync queue.
- **Location Share History:** Complete transparency log of every Ping and location point shared from the phone.

---

## Quick Start (Offline Cairo & Giza Demo Mode)

You can run and test the entire app immediately without cloud keys using the built-in Cairo & Giza demo dataset:

```bash
cd app
flutter pub get
flutter test
flutter run --dart-define=DEMO_MODE=true
```

Demo accounts (one-tap buttons are shown on the login screen):
- **Senior Manager:** `manager@homecare-eg.demo` / `DemoPassword123!`
- **Field Staff (On Shift):** `ahmed.hassan@homecare-eg.demo` / `DemoPassword123!`
- **New Staff (Consent Flow):** `nour.elmasry@homecare-eg.demo` / `DemoPassword123!`

### In-App Backend Setup (No Rebuild Required)

You can connect any installed APK directly to your live Supabase Free project from inside the app UX:
1. Tap **Connect Your Supabase Project** (or the gear icon) on the Login screen — or **More → Backend & Connection Setup** when signed in as Senior Manager.
2. Paste your **Supabase Project URL** (`https://<project-ref>.supabase.co`) and **Supabase Anon / Publishable Key**.
3. Tap **Test** to verify reachability, then **Save & Connect**.
4. Once signed in as Senior Manager, configure your **HQ 500 m geofence**, **Shift Templates**, **Staff Accounts**, and **Team Policies** directly from the app UI.

### GitHub Releases (Downloadable Android APK)

Pushing a version tag (e.g. `git tag v0.1.0 && git push origin v0.1.0`) or running the **Release Android APK** workflow in GitHub Actions automatically builds `work-tracker-android.apk` and attaches it to a GitHub Release.

---

## Production Setup (Supabase Free + FCM + Google Maps)

### 1. Supabase Project
1. Create a free Supabase project at [supabase.com](https://supabase.com).
2. Link and push the SQL migrations & seed data:
   ```bash
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push
   ```
3. Create your first Senior Manager account in **Supabase Dashboard → Authentication → Users**, then insert their `profiles` row with `role = 'senior_manager'` and `team_id = '11111111-1111-1111-1111-111111111111'`.
4. Set Edge Function secrets and deploy all 5 functions:
   ```bash
   supabase secrets set FCM_SERVICE_ACCOUNT_JSON='<contents-of-firebase-service-account.json>'
   supabase secrets set CRON_SECRET='<random-long-secret>'
   supabase functions deploy create-staff-account
   supabase functions deploy ping-staff
   supabase functions deploy ping-all-on-shift
   supabase functions deploy check-late-shifts
   supabase functions deploy prune-old-locations
   ```
5. Schedule `check-late-shifts` every 5–10 minutes and `prune-old-locations` daily (via Supabase Cron or GitHub Actions cron with header `x-cron-secret: <CRON_SECRET>`).

### 2. Firebase Cloud Messaging (Free)
1. Create a Firebase project (Spark free plan is sufficient — FCM is free).
2. Add an Android app with package name `com.worktracker.work_tracker` and place `google-services.json` in `app/android/app/google-services.json`.
3. Download a Firebase Service Account JSON key (Project Settings → Service Accounts) and set it as `FCM_SERVICE_ACCOUNT_JSON` in Supabase Edge Function secrets.

### 3. Google Maps SDK (Android)
1. In Google Cloud Console, enable **Maps SDK for Android** on a billing-enabled project (native Android map loads are unlimited free; do not enable paid Places/Geocoding/Routes APIs).
2. Restrict the API key to Android package `com.worktracker.work_tracker` + your signing SHA-1.

### 4. Build Android APK or Play App Bundle
```bash
cd app
export GOOGLE_MAPS_API_KEY="YOUR_RESTRICTED_ANDROID_MAPS_KEY"

# Direct Pilot APK
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key> \
  --dart-define=GOOGLE_MAPS_API_KEY=$GOOGLE_MAPS_API_KEY

# Play Store Closed Testing App Bundle
flutter build appbundle --release \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key> \
  --dart-define=GOOGLE_MAPS_API_KEY=$GOOGLE_MAPS_API_KEY
```

### Operational Notes (Supabase Free Tier)
- Free Supabase projects pause after ~7 days of zero traffic. Normal daily shifts keep the project active; after extended holidays, resume from the Supabase dashboard.
- Free tier does not include automated backups — export attendance CSV weekly from the **Attendance** tab (or run `pg_dump`).
- Raw location points are automatically pruned after `location_retention_days` (default 90 days) by `prune-old-locations`.
