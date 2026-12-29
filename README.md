<div align="center">
  <img src="docs/assets/app-icon.png" alt="Work Tracker App Icon" width="128" height="128" />
  <h1>Work Tracker</h1>
  <p><strong>Shift Attendance, 500 m HQ Geofence Check-In, On-Demand Ping &amp; Home-Visit Operations</strong></p>
  <p>Built for mobile home-care teams in <strong>Cairo &amp; Giza</strong> • Android-first Flutter App • Supabase Free + FCM + OpenStreetMap</p>
  <p>
    <a href="https://github.com/x-cod3r/Work-Tracker/releases/latest"><strong>⬇ Download Latest Android APK</strong></a> •
    <a href="#-usage-manual"><strong>📖 Usage Manual</strong></a> •
    <a href="#-system-architecture--diagrams"><strong>🗺 Architecture Diagrams</strong></a> •
    <a href="project.md"><strong>📋 Spec (v1.1)</strong></a> •
    <a href="PLAN.md"><strong>🛠 Technical Plan</strong></a>
  </p>
</div>

---

## Why Work Tracker?

Fixed wall-mounted fingerprint devices fail when clinical/home-care staff spend their shifts moving between home visits across Cairo and Giza. Continuous 24/7 GPS tracking drains phone batteries and violates employee privacy.

Work Tracker solves this with **three battery-friendly, privacy-first pillars**:
1. **Automatic 500 m HQ Geofence Check-In ("Mobile Fingerprint")** — Entering the HQ radius during the shift window checks staff in automatically and notifies the Senior Manager.
2. **On-Demand Ping** — The Senior Manager taps **Ping** (or **Ping All**) to wake the staff phone for one fresh GPS fix (≤ 50 m target, 30 s timeout) with accuracy, battery %, and mock-GPS verification.
3. **Strict Shift-Only Privacy** — Zero location data is collected outside shift hours (enforced on-device and server-side), mandatory recorded first-run consent, and a full **Location Share History** log visible to every employee.

---

## 🗺 System Architecture & Diagrams

### 1. High-Level System Architecture

```mermaid
flowchart TB
    subgraph Android["Android Devices (One Flutter App, Two Roles)"]
        MGR["Senior Manager UI\nTeam Board • OpenStreetMap • Ping\nShifts • Visits • Attendance CSV • Audit"]
        STF["Field Staff UI\n500m HQ Geofence • Shift Service\nVisits • Offline Queue • Share History"]
    end

    subgraph Maps["Maps (Free, No API Key)"]
        OSM["OpenStreetMap Tiles\n(flutter_map)"]
    end

    subgraph Push["Push Wake-Up (Free)"]
        FCM["Firebase Cloud Messaging\n(FCM HTTP v1 High-Priority)"]
    end

    subgraph Supa["Supabase Free Tier Backend"]
        AUTH["Supabase Auth\nSingle-Device Enforcement"]
        DB["Postgres + Strict RLS\n11 Tables &amp; Validated RPCs"]
        RT["Supabase Realtime\nLive Board &amp; Ping Updates"]
        EF["Deno Edge Functions\ncreate-staff • ping-staff • ping-all\ncheck-late-shifts • prune-old-locations"]
    end

    MGR -->|HTTPS / JWT| AUTH
    MGR -->|PostgREST &amp; RPCs| DB
    MGR <-->|Live Subscriptions| RT
    MGR -->|Invoke Ping &amp; Onboarding| EF
    MGR -->|Map Tiles| OSM

    STF -->|HTTPS / JWT| AUTH
    STF -->|Geofence, Visits &amp; Fixes| DB
    STF <-->|Single-Device Watch| RT
    EF -->|RS256 OAuth2 Push| FCM
    FCM -->|Wake-Up Data Push| STF
    EF -->|Service Role| DB
```

### 2. On-Demand Ping Sequence (Manager → Staff Phone → Live Map)

```mermaid
sequenceDiagram
    actor Manager as Senior Manager
    participant Edge as Edge Function (ping-staff)
    participant DB as Supabase Postgres (RLS)
    participant FCM as FCM v1 (HIGH Priority)
    participant Phone as Staff Android Phone

    Manager->>Edge: Tap "Ping" (staff_id)
    Edge->>DB: Check role, active shift, consent & 60s rate limit
    alt Not on shift / Rate limited / No consent
        Edge-->>Manager: Clear error (409 / 429 / 403)
    else Eligible
        Edge->>DB: Insert ping_requests (status = sent) + audit_log
        Edge->>FCM: Send HIGH-priority data-only push (ping_id)
        FCM->>Phone: Wake foreground shift service / handler
        Phone->>Phone: Verify shift active + acquire fresh GPS (<= 50m, 30s)
        alt GPS Fix Acquired
            Phone->>DB: RPC submit_ping_response (lat, lng, accuracy, battery, isMock)
            DB->>DB: Check impossible travel (>180 km/h) & update profiles.last_*
            DB-->>Manager: Realtime update ("Updated just now" + accuracy circle)
        else Location Off / Permission Denied / Timeout
            Phone->>DB: RPC submit_ping_response (explicit failure status)
            DB-->>Manager: Show failure reason + last known location & age
        else No Reply Within 60s
            DB->>DB: expire_stale_pings() marks no_response + alerts manager
        end
    end
```

### 3. Shift & 500 m HQ Geofence State Machine

```mermaid
stateDiagram-v2
    [*] --> Scheduled : Manager assigns shift
    Scheduled --> AtHQ : Enter 500m HQ geofence\n(in window, acc <= 500m, 5m debounce)\nor Manual GPS-verified check-in
    Scheduled --> Absent : Manager override (with audit reason)
    Scheduled --> Cancelled : Manager cancels shift

    AtHQ --> InField : Exit 500m HQ geofence\n(left_hq_at stamped)
    AtHQ --> Completed : Exit HQ within checkout window\nor Manual "End Shift"
    InField --> Completed : Return/exit HQ near shift end\nor Manual "End Shift"\n(Tracking stops immediately)

    note right of Scheduled
        If no check-in within 15 min
        of planned_start -> is_late = true
        and Manager notified automatically.
    end note
```

### 4. Home Visit Operational Flow (Zero Patient Medical Data)

```mermaid
flowchart LR
    A["Assigned\n(Ref Code + Cairo/Giza Area)"] --> B["En Route\n(Timestamp + GPS)"]
    B --> C["Arrived\n(Timestamp + GPS)"]
    C --> D["In Visit\n(Timestamp)"]
    D --> E["Completed\n(Manager Notified)"]
    A -.->|Cancel Reason Required| X["Cancelled\n(Manager Notified)"]
    B -.->|Cancel Reason Required| X
    C -.->|Cancel Reason Required| X
    D -.->|Cancel Reason Required| X
```

---

## 📖 Usage Manual

### Part 1 — Installing & First-Time Setup

#### 1. Install on Android
1. Open the **[Latest GitHub Release](https://github.com/x-cod3r/Work-Tracker/releases/latest)** on your Android phone (Android 7.0 / API 24 or newer).
2. Download **`work-tracker-android.apk`** and tap to install (allow *"Install unknown apps"* for your browser/Files app if prompted).

#### 2. Choose Your Mode Right Inside the App UX
When you open **Work Tracker**, you see the **Sign In** screen:

| Mode | When to Use | How to Start |
|---|---|---|
| **Offline Cairo & Giza Demo Mode** | Evaluating the app, training supervisors/nurses, or testing without cloud setup | Tap **Enter as Senior Manager**, **Enter as Field Staff (Ahmed — On Shift)**, or **Enter as New Staff (Consent Flow)** directly on the Login screen. |
| **Live Supabase Project** | Real daily team operations | Tap **Connect Your Supabase Project** (or the gear icon in the top right), paste your **Supabase Project URL** (`https://<ref>.supabase.co`) and **Supabase Anon / Publishable Key**, tap **Test** to verify connectivity, then tap **Save & Connect**. |

> You can switch between Live Supabase and Demo Mode anytime from the Login screen or **Manager → More → Backend & Connection Setup**.

---

### Part 2 — Senior Manager User Manual

After signing in with a `senior_manager` account, you have 5 bottom navigation tabs:

#### 1. Live Team Board (`Board` tab)
- **KPI Strip:** Displays live counts of **On Shift**, **Late**, and **Attention** (mock GPS, impossible travel, low battery, or disabled location).
- **Filters:** Tap `All`, `On Shift`, `Late`, `Needs Attention`, `Cairo`, or `Giza` to focus the team list or map.
- **Interactive OpenStreetMap Toggle:** Tap the **Map icon** (top-right) to view the live Cairo & Giza map showing:
  - **Teal circle + HQ icon:** Your 500 m HQ geofence boundary.
  - **Staff pins:** Teal = At HQ, Blue = In Field, Red = Mock GPS / Impossible Travel alert.
  - **Accuracy rings:** Shows each employee's GPS fix accuracy radius.
  - Tap any staff pin to open their full detail timeline, or tap the **HQ / `+` / `-`** buttons to recenter and zoom.
- **On-Demand Ping:**
  - Tap **Ping** on any active staff card to request a fresh location fix (rate-limited to 1 ping/minute per employee).
  - Tap **Ping All** (top-right) to ping every staff member currently on shift in one tap.
- **Staff Detail & Manual Override:** Tap any staff card to inspect their daily timeline (HQ check-in time & method, HQ departure, recent GPS points, assigned visits, and phone health). Tap **Override** (top-right) to manually adjust a shift status (`Checked In`, `Completed`, `Absent`, etc.) with a mandatory audit reason.

#### 2. Shifts & Roster (`Shifts` tab)
- **Shift Templates:** View existing templates (`Morning 08:00–16:00`, `Evening 16:00–23:59`, `Night 00:00–08:00`) or tap **New Template** to add custom schedules for your operation.
- **Assign Shift:** Tap **+ Assign Shift**, choose the employee, template, and date. Optionally enable **Periodic Shift Points** (off by default to save battery; 15 min or 30 min interval).

#### 3. Home Visits (`Visits` tab)
- Tap **+ New Visit** to assign a home visit:
  - Enter an opaque **Patient Ref Code** (e.g., `PT-1104` — *never enter patient names or clinical/medical details*).
  - Enter the **Cairo / Giza Area** (e.g., `Maadi, Cairo`, `Dokki, Giza`) and optional landmark note (can be disabled globally in Team Settings for strict area-only mode).
  - Choose priority (`Low`, `Normal`, `High`, `Urgent`).
- **Overdue Monitoring:** Visits past their scheduled end time are highlighted with a red border and **`OVERDUE`** badge. Expand any visit card to view the timestamped & GPS-stamped status history.

#### 4. Attendance & Payroll Export (`Attendance` tab)
- Review every employee's planned vs. actual Check-In (with method: `Geofence`, `Manual GPS`, or `Manager Override`), Check-Out, Late Minutes, Worked Hours, and any Override Reason.
- Tap **Export CSV** (top-right) to generate an RFC 4180 CSV file for payroll. You can preview, **Copy CSV**, or **Share File** via WhatsApp, Email, or Google Drive. Every export is automatically recorded in the Audit Log.

#### 5. Operations & Settings (`More` tab)
- **Notifications Inbox:** View HQ arrivals/departures, late check-in alerts, ping failures, new-device sign-ins, low-battery tracking pauses, and anti-spoofing alerts.
- **Staff Accounts:** Tap **+ Add Staff** to create a new employee account (the app displays a one-time temporary password you can copy and share securely). Use the `⋮` menu on any staff card to **Deactivate / Reactivate** an account or **Reset Device Binding** when an employee replaces their phone.
- **HQ Geofence & Team Settings:**
  - Edit your HQ name, coordinates, **geofence radius (default 500 m)**, and optional HQ Wi-Fi SSIDs, or tap **Add HQ** for a second branch.
  - Configure **Default Periodic Tracking** (off by default, 15/30 min), **HQ Exit Auto-Checkout Window** (default 30 min before shift end; set to `0m` for "Left HQ only"), **Late Check-In Threshold** (default 15 min), **Raw Location Retention** (default 90 days), and **Visit Address Notes** toggle.
- **Audit Log:** Read-only append-only ledger of all pings, shift overrides, account creations, device changes, and CSV exports.
- **Backend & Connection Setup:** Update Supabase URL/key or switch modes anytime.

---

### Part 3 — Field Staff User Manual

#### 1. First-Run Privacy Consent (One-Time)
- On first sign-in with manager-provided credentials, read the **Privacy & Location Consent** screen, tick both confirmation checkboxes, and tap **I Agree & Continue**.
- No location permission is requested until you explicitly consent.

#### 2. Phone Reliability Checklist (Important on Xiaomi / Honor / Samsung / OPPO)
- Open **My Shift → Phone Reliability & Battery Checklist** (top-right icon):
  1. Enable **Location Services (GPS)**.
  2. Grant Location Permission **"Allow all the time"** (after reading the in-app disclosure) so automatic 500 m HQ check-in works without opening the app.
  3. Allow **Notifications** (required for Android's active-shift status indicator).
  4. Enable **Battery Optimization Exemption** and follow the brand-specific instructions inside the checklist (Xiaomi MIUI/HyperOS Autostart, Honor/Huawei App Launch, Samsung Never Sleeping Apps, OPPO/Realme Background Activity).

#### 3. Daily Shift Routine (`Shift` tab)
- **Privacy Status Banner:** Clearly shows **`Off Shift — Zero Location Tracking`** outside shift hours and **`On Shift — Location Sharing Active`** during an active shift.
- **Morning Check-In:** Arriving within **500 m of HQ** during your shift window checks you in automatically. If GPS was temporarily weak, tap **Manual Check-In (Verify Inside 500 m HQ)** as a fallback.
- **Leaving HQ & Responding to Pings:** Leaving the 500 m HQ boundary marks you **In Field**. When the manager pings you during your shift, your phone responds automatically with a subtle notification—no action required.
- **End of Shift:** Returning/exiting HQ near shift end or tapping **End Shift & Stop Sharing** immediately stops the foreground shift service and all location sharing.

#### 4. Updating Home Visits (`Visits` tab)
- Each assigned visit shows a single primary button advancing through the workflow:
  **`Mark En Route`** → **`Mark Arrived`** → **`Start Visit`** → **`Complete Visit`**.
- To cancel a visit, tap **Cancel** and enter a brief operational reason (required).
- **Works Offline:** If mobile signal drops in a basement or compound, status updates and shift points are saved locally with their exact original timestamp and synced automatically once signal returns (tap **Sync Now** on the Shift tab to flush manually).

#### 5. Location Share History (`Share Log` tab)
- Inspect every single HQ check-in, manager Ping, visit stamp, and periodic shift point ever uploaded from your phone—including exact timestamp, coordinates, accuracy, battery %, and whether it was requested by the Senior Manager.

---

### Part 4 — Troubleshooting & FAQ

| Issue | Likely Cause & Fix |
|---|---|
| **Ping returns `No response`** | Staff phone is powered off, offline, or killed by OEM battery saver. Open **Phone Reliability Checklist** on the staff phone and disable battery restrictions / enable Autostart. |
| **Ping returns `Location off` or `Permission denied`** | Staff disabled GPS or revoked location permission. Manager board flags `Needs Attention` automatically; staff re-enables GPS in Settings. |
| **Manual Check-In rejected ("Outside HQ radius")** | Staff is farther than the configured HQ radius (default 500 m) or indoor GPS accuracy is worse than 500 m. Step near a window/entrance and retry, or ask the Senior Manager to apply an audited **Override**. |
| **Staff signed out unexpectedly** | Single-device anti-sharing policy detected a sign-in on another phone and alerted the Senior Manager. Sign back in on the authorized phone (or have the manager tap **Reset Device Binding**). |
| **Supabase Free project stops responding after a long holiday** | Supabase Free pauses projects after ~7 days of zero traffic. Open your Supabase Dashboard and click **Restore / Resume Project**. |

---

## 🚀 Production Backend Setup (Supabase Free + FCM)

### 1. Supabase Project (Free Plan)
1. Create a free project at [supabase.com](https://supabase.com).
2. Link and push the SQL migrations & Cairo/Giza seed data:
   ```bash
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push
   ```
3. Create your first Senior Manager account in **Supabase Dashboard → Authentication → Users**, then insert their row into `public.profiles` with `role = 'senior_manager'` and `team_id = '11111111-1111-1111-1111-111111111111'`.
4. Configure Edge Function secrets and deploy all 5 Deno functions:
   ```bash
   supabase secrets set FCM_SERVICE_ACCOUNT_JSON='<contents-of-firebase-service-account.json>'
   supabase secrets set CRON_SECRET='<random-long-secret>'
   supabase functions deploy create-staff-account
   supabase functions deploy ping-staff
   supabase functions deploy ping-all-on-shift
   supabase functions deploy check-late-shifts
   supabase functions deploy prune-old-locations
   ```
5. Schedule `check-late-shifts` every 5–10 minutes and `prune-old-locations` daily (pass header `x-cron-secret: <CRON_SECRET>`).

### 2. Firebase Cloud Messaging (Free)
1. Create a Firebase project on the free Spark plan (FCM push is free on all plans).
2. Add an Android app with package `com.worktracker.work_tracker` and place `google-services.json` at `app/android/app/google-services.json` (or base64-encode it into the `GOOGLE_SERVICES_JSON_B64` GitHub Actions secret for automated APK releases).
3. Download a Firebase Service Account JSON key (Project Settings → Service Accounts) and save it as `FCM_SERVICE_ACCOUNT_JSON` in Supabase Edge Function secrets.

### 3. Local Development & Automated Releases

```bash
cd app
flutter pub get
flutter analyze --fatal-infos
flutter test

# Run locally in Offline Demo Mode
flutter run --dart-define=DEMO_MODE=true

# Build Android Release APK locally
flutter build apk --release
```

Pushing a tag (`git tag v0.x.y && git push origin v0.x.y`) or running **Release Android APK** in GitHub Actions automatically runs static analysis, all unit & widget tests, compiles `work-tracker-android.apk`, and publishes a GitHub Release.

### Operational Notes (Supabase Free Tier)
- **Weekly backups:** Supabase Free does not include automatic backups — use **Attendance → Export CSV** weekly (or run `pg_dump`).
- **500 MB storage cap:** `prune-old-locations` deletes raw `location_points` and `geofence_events` older than `location_retention_days` (default 90 days) while preserving attendance summaries in `shifts`.
