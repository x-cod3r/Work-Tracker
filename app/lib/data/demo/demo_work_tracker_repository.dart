import 'dart:async';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../../core/utils/geo_utils.dart';
import '../../core/utils/time_utils.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../domain/repositories/work_tracker_repository.dart';

/// Offline seeded Cairo & Giza repository implementing every server-side rule
/// (rate limits, geofence debounce/accuracy/shift window, impossible travel,
/// single-device notice, audit logging) for pilot demos and automated tests.
class DemoWorkTrackerRepository implements WorkTrackerRepository {
  DemoWorkTrackerRepository({UserProfile? initialUser}) {
    _seed();
    if (initialUser != null) {
      _currentUserId = initialUser.id;
    }
  }

  static const String managerEmail = 'manager@homecare-eg.demo';
  static const String staffEmail = 'ahmed.hassan@homecare-eg.demo';
  static const String newStaffEmail = 'nour.elmasry@homecare-eg.demo';
  static const String demoPassword = 'DemoPassword123!';

  final _uuid = const Uuid();
  final _deviceStreamController = StreamController<String?>.broadcast();

  String? _currentUserId;
  late Team _team;
  final List<HqLocation> _hqLocations = [];
  final List<ShiftTemplate> _templates = [];
  final Map<String, UserProfile> _profiles = {};
  final Map<String, String> _passwords = {};
  final List<Shift> _shifts = [];
  final List<Visit> _visits = [];
  final List<LocationPoint> _locationPoints = [];
  final List<PingRequest> _pings = [];
  final List<AppNotification> _notifications = [];
  final List<AuditLogEntry> _auditLogs = [];
  final Map<String, DateTime> _lastGeofenceAccepted = {};

  @override
  bool get isDemoMode => true;

  void _seed() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final morningStart = today.add(const Duration(hours: 8));
    final morningEnd = today.add(const Duration(hours: 16));
    const teamId = 'team-cairo-giza';

    _team = const Team(
      id: teamId,
      name: 'Cairo & Giza Home Care',
      managerId: 'mgr-1',
      lateThresholdMin: 15,
      checkinWindowBeforeMin: 60,
      hqExitCheckoutWindowMin: 30,
      defaultPeriodicTracking: false,
      defaultPeriodicIntervalMin: 15,
      lowBatteryThresholdPct: 15,
      locationRetentionDays: 90,
      allowVisitAddressNotes: true,
    );

    _hqLocations.add(
      const HqLocation(
        id: 'hq-maadi',
        teamId: teamId,
        name: 'Maadi Main HQ',
        lat: 29.9602,
        lng: 31.2569,
        radiusM: 500,
        wifiSsids: ['HomeCare-HQ-5G', 'HomeCare-HQ'],
      ),
    );

    _templates.addAll(const [
      ShiftTemplate(
        id: 'tpl-morning',
        teamId: teamId,
        name: 'Morning',
        startTime: '08:00',
        endTime: '16:00',
      ),
      ShiftTemplate(
        id: 'tpl-evening',
        teamId: teamId,
        name: 'Evening',
        startTime: '16:00',
        endTime: '23:59',
      ),
      ShiftTemplate(
        id: 'tpl-night',
        teamId: teamId,
        name: 'Night',
        startTime: '00:00',
        endTime: '08:00',
      ),
    ]);

    final seededProfiles = [
      UserProfile(
        id: 'mgr-1',
        teamId: teamId,
        name: 'Dr. Tarek Mansour',
        phone: '+20 100 555 0100',
        email: managerEmail,
        role: UserRole.seniorManager,
        consentAt: now.subtract(const Duration(days: 30)),
        consentVersion: '1.0.0-eg',
      ),
      UserProfile(
        id: 'staff-1',
        teamId: teamId,
        name: 'Ahmed Hassan',
        phone: '+20 100 555 0101',
        email: staffEmail,
        role: UserRole.staff,
        deviceId: 'dev-ahmed-01',
        fcmToken: 'demo-fcm-ahmed',
        consentAt: now.subtract(const Duration(days: 14)),
        consentVersion: '1.0.0-eg',
        lastLat: 30.0444, // Dokki / Central Cairo
        lastLng: 31.2119,
        lastAccuracyM: 18,
        lastLocationAt: now.subtract(const Duration(minutes: 4)),
        lastBatteryPct: 78,
        deviceHealth: const DeviceHealth(
          locationServiceEnabled: true,
          locationPermissionGranted: true,
          backgroundLocationGranted: true,
          notificationsGranted: true,
          batteryOptimizationIgnored: true,
        ),
      ),
      UserProfile(
        id: 'staff-2',
        teamId: teamId,
        name: 'Mariam Abdelrahman',
        phone: '+20 100 555 0102',
        email: 'mariam.a@homecare-eg.demo',
        role: UserRole.staff,
        deviceId: 'dev-mariam-01',
        fcmToken: 'demo-fcm-mariam',
        consentAt: now.subtract(const Duration(days: 12)),
        consentVersion: '1.0.0-eg',
        lastLat: 29.9610, // At Maadi HQ
        lastLng: 31.2575,
        lastAccuracyM: 14,
        lastLocationAt: now.subtract(const Duration(minutes: 2)),
        lastBatteryPct: 91,
        deviceHealth: const DeviceHealth(
          locationServiceEnabled: true,
          locationPermissionGranted: true,
          backgroundLocationGranted: true,
          notificationsGranted: true,
          batteryOptimizationIgnored: true,
        ),
      ),
      UserProfile(
        id: 'staff-3',
        teamId: teamId,
        name: 'Youssef El-Sayed',
        phone: '+20 100 555 0103',
        email: 'youssef.s@homecare-eg.demo',
        role: UserRole.staff,
        deviceId: 'dev-youssef-01',
        fcmToken: 'demo-fcm-youssef',
        consentAt: now.subtract(const Duration(days: 10)),
        consentVersion: '1.0.0-eg',
        lastLat: 30.0561, // Nasr City
        lastLng: 31.3301,
        lastAccuracyM: 32,
        lastLocationAt: now.subtract(const Duration(minutes: 19)),
        lastBatteryPct: 13, // Low battery alert
        deviceHealth: const DeviceHealth(
          locationServiceEnabled: true,
          locationPermissionGranted: true,
          backgroundLocationGranted: true,
          notificationsGranted: true,
          batteryOptimizationIgnored: false,
        ),
      ),
      UserProfile(
        id: 'staff-4',
        teamId: teamId,
        name: 'Salma Ibrahim',
        phone: '+20 100 555 0104',
        email: 'salma.i@homecare-eg.demo',
        role: UserRole.staff,
        deviceId: 'dev-salma-01',
        fcmToken: 'demo-fcm-salma',
        consentAt: now.subtract(const Duration(days: 8)),
        consentVersion: '1.0.0-eg',
        lastLat: 30.0131, // Giza / Mohandessin
        lastLng: 31.2089,
        lastAccuracyM: 22,
        lastLocationAt: now.subtract(const Duration(minutes: 8)),
        lastBatteryPct: 64,
        lastIsMock: true, // Mock GPS flag demo
        deviceHealth: const DeviceHealth(
          locationServiceEnabled: true,
          locationPermissionGranted: true,
          backgroundLocationGranted: true,
          notificationsGranted: true,
          batteryOptimizationIgnored: true,
        ),
      ),
      UserProfile(
        id: 'staff-5',
        teamId: teamId,
        name: 'Omar Khaled',
        phone: '+20 100 555 0105',
        email: 'omar.k@homecare-eg.demo',
        role: UserRole.staff,
        deviceId: 'dev-omar-01',
        fcmToken: 'demo-fcm-omar',
        consentAt: now.subtract(const Duration(days: 5)),
        consentVersion: '1.0.0-eg',
        lastBatteryPct: 55,
        deviceHealth: const DeviceHealth(
          locationServiceEnabled: false,
          locationPermissionGranted: true,
          backgroundLocationGranted: false,
          notificationsGranted: true,
          batteryOptimizationIgnored: false,
        ),
      ),
      UserProfile(
        id: 'staff-6',
        teamId: teamId,
        name: 'Nour El-Masry',
        phone: '+20 100 555 0106',
        email: newStaffEmail,
        role: UserRole.staff,
        // No consent yet — exercises first-run consent gate!
        consentAt: null,
        consentVersion: null,
      ),
    ];

    for (final p in seededProfiles) {
      _profiles[p.id] = p;
      _passwords[p.email.toLowerCase()] = demoPassword;
    }

    _shifts.addAll([
      Shift(
        id: 'shift-1',
        teamId: teamId,
        staffId: 'staff-1',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: morningStart,
        plannedEnd: morningEnd,
        checkInAt: morningStart.subtract(const Duration(minutes: 7)),
        checkInMethod: AttendanceMethod.geofence,
        leftHqAt: morningStart.add(const Duration(minutes: 25)),
        status: ShiftStatus.onShift,
        periodicTrackingEnabled: true,
        periodicIntervalMin: 15,
      ),
      Shift(
        id: 'shift-2',
        teamId: teamId,
        staffId: 'staff-2',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: morningStart,
        plannedEnd: morningEnd,
        checkInAt: morningStart.subtract(const Duration(minutes: 4)),
        checkInMethod: AttendanceMethod.geofence,
        status: ShiftStatus.checkedIn,
      ),
      Shift(
        id: 'shift-3',
        teamId: teamId,
        staffId: 'staff-3',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: morningStart,
        plannedEnd: morningEnd,
        checkInAt: morningStart.add(const Duration(minutes: 22)),
        checkInMethod: AttendanceMethod.manual,
        leftHqAt: morningStart.add(const Duration(minutes: 40)),
        status: ShiftStatus.onShift,
        isLate: true,
        lateMinutes: 22,
        periodicTrackingEnabled: true,
        periodicIntervalMin: 30,
      ),
      Shift(
        id: 'shift-4',
        teamId: teamId,
        staffId: 'staff-4',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: morningStart,
        plannedEnd: morningEnd,
        checkInAt: morningStart.add(const Duration(minutes: 3)),
        checkInMethod: AttendanceMethod.geofence,
        leftHqAt: morningStart.add(const Duration(minutes: 31)),
        status: ShiftStatus.onShift,
      ),
      Shift(
        id: 'shift-5',
        teamId: teamId,
        staffId: 'staff-5',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: morningStart,
        plannedEnd: morningEnd,
        status: ShiftStatus.scheduled,
        isLate: true,
        lateMinutes: 35,
      ),
      Shift(
        id: 'shift-6',
        teamId: teamId,
        staffId: 'staff-6',
        templateId: 'tpl-morning',
        shiftDate: today,
        plannedStart: now.subtract(const Duration(minutes: 20)),
        plannedEnd: now.add(const Duration(hours: 7)),
        status: ShiftStatus.scheduled,
      ),
    ]);

    _visits.addAll([
      Visit(
        id: 'visit-1',
        teamId: teamId,
        staffId: 'staff-1',
        patientRef: 'PT-1042',
        area: 'Dokki, Giza',
        addressNote: 'Near Shooting Club Gate 3 (no patient name)',
        scheduledStart: now.subtract(const Duration(minutes: 20)),
        scheduledEnd: now.add(const Duration(minutes: 40)),
        priority: VisitPriority.high,
        status: VisitStatus.inVisit,
        statusHistory: [
          VisitStatusEntry(
            status: VisitStatus.enRoute,
            at: now.subtract(const Duration(minutes: 45)),
            by: 'staff-1',
          ),
          VisitStatusEntry(
            status: VisitStatus.arrived,
            at: now.subtract(const Duration(minutes: 24)),
            by: 'staff-1',
            lat: 30.0444,
            lng: 31.2119,
          ),
          VisitStatusEntry(
            status: VisitStatus.inVisit,
            at: now.subtract(const Duration(minutes: 20)),
            by: 'staff-1',
          ),
        ],
      ),
      Visit(
        id: 'visit-2',
        teamId: teamId,
        staffId: 'staff-1',
        patientRef: 'PT-1088',
        area: 'Zamalek, Cairo',
        addressNote: '26th of July Corridor, Building B',
        scheduledStart: now.add(const Duration(hours: 1)),
        scheduledEnd: now.add(const Duration(hours: 2)),
        priority: VisitPriority.normal,
        status: VisitStatus.assigned,
      ),
      Visit(
        id: 'visit-3',
        teamId: teamId,
        staffId: 'staff-3',
        patientRef: 'PT-1019',
        area: 'Nasr City, Cairo',
        addressNote: 'Abbas El-Akkad sector',
        scheduledStart: now.subtract(const Duration(hours: 2)),
        scheduledEnd: now.subtract(const Duration(minutes: 25)),
        priority: VisitPriority.urgent,
        status: VisitStatus.enRoute, // Overdue!
      ),
      Visit(
        id: 'visit-4',
        teamId: teamId,
        staffId: 'staff-4',
        patientRef: 'PT-1055',
        area: 'Mohandessin, Giza',
        addressNote: 'Lebanon Square area',
        scheduledStart: now.subtract(const Duration(hours: 1)),
        scheduledEnd: now.add(const Duration(minutes: 15)),
        priority: VisitPriority.normal,
        status: VisitStatus.arrived,
      ),
      Visit(
        id: 'visit-5',
        teamId: teamId,
        staffId: 'staff-2',
        patientRef: 'PT-1091',
        area: 'Maadi, Cairo',
        addressNote: 'Degla Square sector',
        scheduledStart: now.add(const Duration(minutes: 30)),
        scheduledEnd: now.add(const Duration(hours: 1, minutes: 30)),
        priority: VisitPriority.normal,
        status: VisitStatus.assigned,
      ),
    ]);

    _locationPoints.addAll([
      LocationPoint(
        id: 'pt-1',
        teamId: teamId,
        staffId: 'staff-1',
        shiftId: 'shift-1',
        lat: 29.9605,
        lng: 31.2571,
        accuracyM: 16,
        batteryPct: 86,
        source: LocationSource.checkIn,
        recordedAt: morningStart.subtract(const Duration(minutes: 7)),
        receivedAt: morningStart.subtract(const Duration(minutes: 7)),
      ),
      LocationPoint(
        id: 'pt-2',
        teamId: teamId,
        staffId: 'staff-1',
        shiftId: 'shift-1',
        lat: 30.0444,
        lng: 31.2119,
        accuracyM: 18,
        batteryPct: 78,
        source: LocationSource.ping,
        requestedBy: 'mgr-1',
        recordedAt: now.subtract(const Duration(minutes: 4)),
        receivedAt: now.subtract(const Duration(minutes: 4)),
      ),
      LocationPoint(
        id: 'pt-3',
        teamId: teamId,
        staffId: 'staff-4',
        shiftId: 'shift-4',
        lat: 30.0131,
        lng: 31.2089,
        accuracyM: 22,
        batteryPct: 64,
        source: LocationSource.ping,
        isMock: true,
        requestedBy: 'mgr-1',
        recordedAt: now.subtract(const Duration(minutes: 8)),
        receivedAt: now.subtract(const Duration(minutes: 8)),
      ),
    ]);

    _pings.addAll([
      PingRequest(
        id: 'ping-1',
        teamId: teamId,
        staffId: 'staff-1',
        requestedBy: 'mgr-1',
        status: PingStatus.answered,
        locationPointId: 'pt-2',
        createdAt: now.subtract(const Duration(minutes: 5)),
        answeredAt: now.subtract(const Duration(minutes: 4)),
      ),
      PingRequest(
        id: 'ping-2',
        teamId: teamId,
        staffId: 'staff-4',
        requestedBy: 'mgr-1',
        status: PingStatus.answered,
        locationPointId: 'pt-3',
        createdAt: now.subtract(const Duration(minutes: 9)),
        answeredAt: now.subtract(const Duration(minutes: 8)),
      ),
    ]);

    _notifications.addAll([
      AppNotification(
        id: 'notif-1',
        teamId: teamId,
        userId: 'mgr-1',
        type: 'hq_arrival',
        title: 'Ahmed Hassan arrived at Maadi Main HQ',
        body: 'Automatic HQ geofence check-in (accuracy 16 m).',
        createdAt: morningStart.subtract(const Duration(minutes: 7)),
      ),
      AppNotification(
        id: 'notif-2',
        teamId: teamId,
        userId: 'mgr-1',
        type: 'late_checkin',
        title: 'Late check-in: Omar Khaled',
        body: 'Omar Khaled has not checked in at HQ (35 min past shift start).',
        createdAt: morningStart.add(const Duration(minutes: 16)),
      ),
      AppNotification(
        id: 'notif-3',
        teamId: teamId,
        userId: 'mgr-1',
        type: 'mock_location_detected',
        title: 'Mock GPS detected',
        body: 'Salma Ibrahim submitted a mocked GPS fix (ping).',
        createdAt: now.subtract(const Duration(minutes: 8)),
      ),
      AppNotification(
        id: 'notif-4',
        teamId: teamId,
        userId: 'mgr-1',
        type: 'low_battery_pause',
        title: 'Tracking paused (low battery)',
        body: 'Youssef El-Sayed periodic tracking paused at 13% battery.',
        createdAt: now.subtract(const Duration(minutes: 19)),
      ),
      AppNotification(
        id: 'notif-5',
        teamId: teamId,
        userId: 'staff-1',
        type: 'visit_assigned',
        title: 'New visit assigned: PT-1088',
        body: 'Zamalek, Cairo — scheduled for ${TimeUtils.formatHm(now.add(const Duration(hours: 1)))}.',
        createdAt: now.subtract(const Duration(minutes: 30)),
      ),
    ]);

    _auditLogs.addAll([
      AuditLogEntry(
        id: 'aud-1',
        teamId: teamId,
        actorId: 'mgr-1',
        action: 'ping_requested',
        targetType: 'profile',
        targetId: 'staff-1',
        details: const {'staff_name': 'Ahmed Hassan', 'result': 'answered'},
        createdAt: now.subtract(const Duration(minutes: 5)),
      ),
      AuditLogEntry(
        id: 'aud-2',
        teamId: teamId,
        actorId: 'mgr-1',
        action: 'ping_requested',
        targetType: 'profile',
        targetId: 'staff-4',
        details: const {'staff_name': 'Salma Ibrahim', 'mock_flagged': true},
        createdAt: now.subtract(const Duration(minutes: 9)),
      ),
    ]);
  }

  UserProfile get _currentProfile {
    if (_currentUserId == null || !_profiles.containsKey(_currentUserId)) {
      throw StateError('Not signed in');
    }
    return _profiles[_currentUserId!]!;
  }

  void _notifyManagers(String type, String title, String body,
      [Map<String, dynamic> data = const {}]) {
    for (final p in _profiles.values) {
      if (p.role == UserRole.seniorManager && p.active) {
        _notifications.insert(
          0,
          AppNotification(
            id: _uuid.v4(),
            teamId: _team.id,
            userId: p.id,
            type: type,
            title: title,
            body: body,
            data: data,
            createdAt: DateTime.now(),
          ),
        );
      }
    }
  }

  void _addAudit(String action, String targetType, String? targetId,
      [Map<String, dynamic> details = const {}]) {
    _auditLogs.insert(
      0,
      AuditLogEntry(
        id: _uuid.v4(),
        teamId: _team.id,
        actorId: _currentUserId,
        action: action,
        targetType: targetType,
        targetId: targetId,
        details: details,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<UserProfile?> getCurrentProfile() async =>
      _currentUserId == null ? null : _profiles[_currentUserId];

  @override
  Future<UserProfile> signIn({
    required String email,
    required String password,
    required String deviceId,
    String? fcmToken,
  }) async {
    final normalized = email.trim().toLowerCase();
    final match = _profiles.values.where(
      (p) => p.email.toLowerCase() == normalized,
    );
    if (match.isEmpty || _passwords[normalized] != password) {
      throw StateError('Invalid email or password.');
    }
    final profile = match.first;
    if (!profile.active) {
      throw StateError('This account has been deactivated by the manager.');
    }

    final changed =
        profile.deviceId != null && profile.deviceId != deviceId;
    final updated = profile.copyWith(
      deviceId: deviceId,
      deviceUpdatedAt: DateTime.now(),
      fcmToken: fcmToken ?? profile.fcmToken ?? 'demo-fcm-${profile.id}',
    );
    _profiles[profile.id] = updated;
    _currentUserId = profile.id;
    _deviceStreamController.add(deviceId);

    if (changed && profile.role == UserRole.staff) {
      _notifyManagers(
        'new_device_signin',
        'New device sign-in',
        '${profile.name} signed in on a new device. Previous session signed out.',
        {'staff_id': profile.id},
      );
      _addAudit('new_device_signin', 'profile', profile.id, {
        'previous_device_id': profile.deviceId,
        'new_device_id': deviceId,
      });
    }
    return updated;
  }

  @override
  Future<void> signOut() async {
    _currentUserId = null;
  }

  @override
  Future<void> recordConsent(String consentVersion) async {
    final p = _currentProfile;
    _profiles[p.id] = p.copyWith(
      consentAt: DateTime.now(),
      consentVersion: consentVersion,
    );
    _addAudit('consent_recorded', 'profile', p.id, {
      'consent_version': consentVersion,
    });
  }

  @override
  Future<void> updateDeviceHealth(DeviceHealth health) async {
    final p = _currentProfile;
    _profiles[p.id] = p.copyWith(deviceHealth: health);
    if (p.role == UserRole.staff && health.needsAttention) {
      final activeShift = await getTodayShiftForStaff(p.id);
      if (activeShift != null && activeShift.isActive) {
        _notifyManagers(
          'permission_revoked',
          'Location issue on shift',
          '${p.name} has location disabled or permission revoked while on shift.',
          {'staff_id': p.id},
        );
      }
    }
  }

  @override
  Future<void> syncFcmToken(String fcmToken) async {
    if (_currentUserId == null) return;
    final p = _currentProfile;
    _profiles[p.id] = p.copyWith(fcmToken: fcmToken);
  }

  @override
  Stream<String?> watchActiveDeviceId(String userId) =>
      _deviceStreamController.stream;

  @override
  Future<Team> getTeam() async => _team;

  @override
  Future<Team> updateTeam(Team updated) async {
    _team = updated;
    _addAudit('team_settings_updated', 'team', _team.id, updated.toUpdateMap());
    return _team;
  }

  @override
  Future<List<HqLocation>> getHqLocations() async =>
      List.unmodifiable(_hqLocations);

  @override
  Future<HqLocation> saveHqLocation(HqLocation hq) async {
    final idx = _hqLocations.indexWhere((e) => e.id == hq.id);
    if (idx >= 0) {
      _hqLocations[idx] = hq;
      _addAudit('hq_updated', 'hq_location', hq.id, {
        'name': hq.name,
        'radius_m': hq.radiusM,
      });
      return hq;
    }
    final created = HqLocation(
      id: _uuid.v4(),
      teamId: _team.id,
      name: hq.name,
      lat: hq.lat,
      lng: hq.lng,
      radiusM: hq.radiusM,
      wifiSsids: hq.wifiSsids,
      active: hq.active,
    );
    _hqLocations.add(created);
    _addAudit('hq_created', 'hq_location', created.id, {
      'name': created.name,
      'radius_m': created.radiusM,
    });
    return created;
  }

  @override
  Future<List<ShiftTemplate>> getShiftTemplates() async =>
      List.unmodifiable(_templates);

  @override
  Future<ShiftTemplate> createShiftTemplate({
    required String name,
    required String startTime,
    required String endTime,
  }) async {
    final tpl = ShiftTemplate(
      id: _uuid.v4(),
      teamId: _team.id,
      name: name,
      startTime: startTime,
      endTime: endTime,
    );
    _templates.add(tpl);
    return tpl;
  }

  @override
  Future<List<UserProfile>> getTeamStaff() async {
    final staff = _profiles.values
        .where((p) => p.role == UserRole.staff)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return staff;
  }

  @override
  Future<StaffCreationResult> createStaffAccount({
    required String name,
    required String email,
    String? phone,
    String? password,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (_passwords.containsKey(normalized)) {
      throw StateError('An account with $normalized already exists.');
    }
    final tempPass = (password != null && password.trim().isNotEmpty)
        ? password.trim()
        : 'WT-${_uuid.v4().substring(0, 8)}!';
    final id = _uuid.v4();
    _profiles[id] = UserProfile(
      id: id,
      teamId: _team.id,
      name: name.trim(),
      phone: phone?.trim(),
      email: normalized,
      role: UserRole.staff,
    );
    _passwords[normalized] = tempPass;
    _addAudit('staff_account_created', 'profile', id, {
      'name': name.trim(),
      'email': normalized,
    });
    return StaffCreationResult(
      userId: id,
      email: normalized,
      temporaryPassword: tempPass,
    );
  }

  @override
  Future<void> setStaffActive(String staffId, bool active) async {
    final existing = _profiles[staffId];
    if (existing == null) return;
    _profiles[staffId] = existing.copyWith(active: active);
    _addAudit(
      active ? 'staff_reactivated' : 'staff_deactivated',
      'profile',
      staffId,
      {'name': existing.name},
    );
  }

  @override
  Future<void> resetStaffDevice(String staffId) async {
    final existing = _profiles[staffId];
    if (existing == null) return;
    _profiles[staffId] = UserProfile(
      id: existing.id,
      teamId: existing.teamId,
      name: existing.name,
      phone: existing.phone,
      email: existing.email,
      role: existing.role,
      active: existing.active,
      consentAt: existing.consentAt,
      consentVersion: existing.consentVersion,
      lastLat: existing.lastLat,
      lastLng: existing.lastLng,
      lastAccuracyM: existing.lastAccuracyM,
      lastLocationAt: existing.lastLocationAt,
      lastBatteryPct: existing.lastBatteryPct,
      lastIsMock: existing.lastIsMock,
      lastImpossibleTravel: existing.lastImpossibleTravel,
      deviceHealth: existing.deviceHealth,
    );
    _addAudit('staff_device_reset', 'profile', staffId, {
      'name': existing.name,
    });
  }

  @override
  Future<List<Shift>> getShifts({DateTime? from, DateTime? to}) async {
    final list = _shifts.where((s) {
      if (from != null &&
          s.shiftDate.isBefore(DateTime(from.year, from.month, from.day))) {
        return false;
      }
      if (to != null &&
          s.shiftDate.isAfter(DateTime(to.year, to.month, to.day, 23, 59))) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.plannedStart.compareTo(a.plannedStart));
    return list;
  }

  @override
  Future<Shift?> getTodayShiftForStaff(String staffId) async {
    final matches = _shifts.where((s) => s.staffId == staffId).toList()
      ..sort((a, b) => b.plannedStart.compareTo(a.plannedStart));
    return matches.isEmpty ? null : matches.first;
  }

  @override
  Future<Shift> createShift({
    required String staffId,
    String? templateId,
    required DateTime shiftDate,
    required DateTime plannedStart,
    required DateTime plannedEnd,
    bool? periodicTrackingEnabled,
    int? periodicIntervalMin,
  }) async {
    final shift = Shift(
      id: _uuid.v4(),
      teamId: _team.id,
      staffId: staffId,
      templateId: templateId,
      shiftDate: shiftDate,
      plannedStart: plannedStart,
      plannedEnd: plannedEnd,
      status: ShiftStatus.scheduled,
      periodicTrackingEnabled: periodicTrackingEnabled,
      periodicIntervalMin: periodicIntervalMin,
    );
    _shifts.insert(0, shift);
    _addAudit('shift_created', 'shift', shift.id, {
      'staff_id': staffId,
      'date': TimeUtils.formatDate(shiftDate),
    });
    return shift;
  }

  @override
  Future<void> overrideShift({
    required String shiftId,
    required ShiftStatus status,
    required String reason,
    DateTime? checkInAt,
    DateTime? checkOutAt,
  }) async {
    if (reason.trim().length < 3) {
      throw StateError('Override reason is required (min 3 characters).');
    }
    final idx = _shifts.indexWhere((s) => s.id == shiftId);
    if (idx < 0) throw StateError('Shift not found');
    final existing = _shifts[idx];
    final now = DateTime.now();
    _shifts[idx] = existing.copyWith(
      status: status,
      checkInAt: checkInAt ??
          (status.isActive || status == ShiftStatus.completed
              ? (existing.checkInAt ?? now)
              : existing.checkInAt),
      checkInMethod:
          existing.checkInMethod ?? AttendanceMethod.override,
      checkOutAt: checkOutAt ??
          (status == ShiftStatus.completed
              ? (existing.checkOutAt ?? now)
              : existing.checkOutAt),
      checkOutMethod: status == ShiftStatus.completed
          ? AttendanceMethod.override
          : existing.checkOutMethod,
      overrideReason: reason.trim(),
      overrideBy: _currentUserId,
    );
    _addAudit('shift_override', 'shift', shiftId, {
      'previous_status': existing.status.dbValue,
      'new_status': status.dbValue,
      'reason': reason.trim(),
    });
  }

  LocationPoint _recordPoint({
    required String staffId,
    required String shiftId,
    required double lat,
    required double lng,
    required double accuracyM,
    required LocationSource source,
    int? batteryPct,
    bool isMock = false,
    String? requestedBy,
    DateTime? recordedAt,
  }) {
    final ts = recordedAt ?? DateTime.now();
    double? speedKmh;
    bool impossible = false;
    final prevList = _locationPoints
        .where((p) => p.staffId == staffId && p.shiftId == shiftId)
        .toList();
    if (prevList.isNotEmpty) {
      final prev = prevList.first;
      speedKmh = GeoUtils.speedKmh(
        lat1: prev.lat,
        lng1: prev.lng,
        at1: prev.recordedAt,
        lat2: lat,
        lng2: lng,
        at2: ts,
      );
      impossible = GeoUtils.isImpossibleTravel(
        lat1: prev.lat,
        lng1: prev.lng,
        at1: prev.recordedAt,
        lat2: lat,
        lng2: lng,
        at2: ts,
      );
    }

    final point = LocationPoint(
      id: _uuid.v4(),
      teamId: _team.id,
      staffId: staffId,
      shiftId: shiftId,
      lat: lat,
      lng: lng,
      accuracyM: accuracyM,
      batteryPct: batteryPct,
      source: source,
      isMock: isMock,
      speedKmh: speedKmh,
      impossibleTravel: impossible,
      requestedBy: requestedBy,
      recordedAt: ts,
      receivedAt: DateTime.now(),
    );
    _locationPoints.insert(0, point);

    final prof = _profiles[staffId];
    if (prof != null) {
      _profiles[staffId] = prof.copyWith(
        lastLat: lat,
        lastLng: lng,
        lastAccuracyM: accuracyM,
        lastLocationAt: ts,
        lastBatteryPct: batteryPct ?? prof.lastBatteryPct,
        lastIsMock: isMock,
        lastImpossibleTravel: impossible,
      );
      if (isMock) {
        _notifyManagers(
          'mock_location_detected',
          'Mock GPS detected',
          '${prof.name} submitted a mocked GPS fix (${source.label}).',
          {'staff_id': staffId},
        );
      } else if (impossible) {
        _notifyManagers(
          'impossible_travel',
          'Impossible travel speed detected',
          '${prof.name} moved at ${speedKmh?.round()} km/h between consecutive fixes.',
          {'staff_id': staffId},
        );
      }
    }
    return point;
  }

  @override
  Future<Map<String, dynamic>> processGeofenceEvent({
    required String hqId,
    required GeofenceEventType event,
    required double lat,
    required double lng,
    required double accuracyM,
    int? batteryPct,
    bool isMock = false,
    bool wifiMatched = false,
    DateTime? recordedAt,
  }) async {
    final profile = _currentProfile;
    if (!profile.hasConsented) {
      throw StateError('Consent required before geofence check-in.');
    }
    final hq = _hqLocations.firstWhere((e) => e.id == hqId);
    final ts = recordedAt ?? DateTime.now();
    final shiftIdx = _shifts.indexWhere(
      (s) =>
          s.staffId == profile.id &&
          (s.status == ShiftStatus.scheduled || s.isActive) &&
          TimeUtils.isWithinShiftWindow(
            timestamp: ts,
            plannedStart: s.plannedStart,
            plannedEnd: s.plannedEnd,
            beforeMinutes: _team.checkinWindowBeforeMin,
          ),
    );
    if (shiftIdx < 0) {
      return {'accepted': false, 'reason': 'outside_shift_window'};
    }
    if (accuracyM > hq.radiusM) {
      return {'accepted': false, 'reason': 'accuracy_exceeds_radius'};
    }

    final debounceKey = '${profile.id}:${hq.id}:${event.dbValue}';
    final lastAt = _lastGeofenceAccepted[debounceKey];
    if (lastAt != null && ts.difference(lastAt).inMinutes < 5) {
      return {'accepted': false, 'reason': 'debounced_within_5m'};
    }
    _lastGeofenceAccepted[debounceKey] = ts;

    final shift = _shifts[shiftIdx];
    if (event == GeofenceEventType.enter &&
        shift.status == ShiftStatus.scheduled) {
      final lateMin = math.max(0, ts.difference(shift.plannedStart).inMinutes);
      _shifts[shiftIdx] = shift.copyWith(
        status: ShiftStatus.checkedIn,
        checkInAt: ts,
        checkInMethod: AttendanceMethod.geofence,
        isLate: lateMin >= _team.lateThresholdMin,
        lateMinutes: lateMin,
      );
      _recordPoint(
        staffId: profile.id,
        shiftId: shift.id,
        lat: lat,
        lng: lng,
        accuracyM: accuracyM,
        batteryPct: batteryPct ?? 85,
        source: LocationSource.checkIn,
        isMock: isMock,
        recordedAt: ts,
      );
      _notifyManagers(
        'hq_arrival',
        '${profile.name} arrived at ${hq.name}',
        'Automatic HQ geofence check-in.',
        {'staff_id': profile.id, 'shift_id': shift.id},
      );
      return {'accepted': true, 'action': 'checked_in'};
    }

    if (event == GeofenceEventType.exit && shift.isActive) {
      final checkoutThreshold = shift.plannedEnd.subtract(
        Duration(minutes: _team.hqExitCheckoutWindowMin),
      );
      if (_team.hqExitCheckoutWindowMin > 0 && !ts.isBefore(checkoutThreshold)) {
        _shifts[shiftIdx] = shift.copyWith(
          status: ShiftStatus.completed,
          checkOutAt: ts,
          checkOutMethod: AttendanceMethod.geofence,
        );
        _notifyManagers(
          'shift_checkout',
          '${profile.name} checked out',
          'Automatic geofence check-out near shift end.',
        );
        return {'accepted': true, 'action': 'checked_out'};
      }
      if (shift.status == ShiftStatus.checkedIn) {
        _shifts[shiftIdx] = shift.copyWith(
          status: ShiftStatus.onShift,
          leftHqAt: ts,
        );
        _notifyManagers(
          'hq_departure',
          '${profile.name} left ${hq.name}',
          'Staff departed HQ and is now in the field.',
        );
        return {'accepted': true, 'action': 'left_hq'};
      }
    }

    return {'accepted': true, 'action': 'ignored'};
  }

  @override
  Future<Map<String, dynamic>> manualCheckIn({
    required String shiftId,
    required String hqId,
    required double lat,
    required double lng,
    required double accuracyM,
    int? batteryPct,
    bool isMock = false,
    DateTime? recordedAt,
  }) async {
    final profile = _currentProfile;
    final hq = _hqLocations.firstWhere((e) => e.id == hqId);
    final idx = _shifts.indexWhere((s) => s.id == shiftId);
    if (idx < 0) throw StateError('Shift not found');

    final distM = GeoUtils.distanceMeters(lat, lng, hq.lat, hq.lng);
    if (distM > hq.radiusM) {
      throw StateError(
        'Outside ${hq.name} radius (${distM.round()} m away, limit ${hq.radiusM} m).',
      );
    }
    if (accuracyM > hq.radiusM) {
      throw StateError(
        'GPS accuracy (${accuracyM.round()} m) exceeds HQ radius (${hq.radiusM} m).',
      );
    }

    final ts = recordedAt ?? DateTime.now();
    final shift = _shifts[idx];
    final lateMin = math.max(0, ts.difference(shift.plannedStart).inMinutes);
    _shifts[idx] = shift.copyWith(
      status: ShiftStatus.checkedIn,
      checkInAt: ts,
      checkInMethod: AttendanceMethod.manual,
      isLate: lateMin >= _team.lateThresholdMin,
      lateMinutes: lateMin,
    );
    _recordPoint(
      staffId: profile.id,
      shiftId: shift.id,
      lat: lat,
      lng: lng,
      accuracyM: accuracyM,
      batteryPct: batteryPct ?? 82,
      source: LocationSource.checkIn,
      isMock: isMock,
      recordedAt: ts,
    );
    _notifyManagers(
      'hq_arrival',
      '${profile.name} checked in at ${hq.name}',
      'Manual GPS-verified check-in (${distM.round()} m from HQ).',
    );
    return {'status': 'checked_in', 'distance_m': distM.round()};
  }

  @override
  Future<void> endShift({required String shiftId, DateTime? recordedAt}) async {
    final profile = _currentProfile;
    final idx = _shifts.indexWhere((s) => s.id == shiftId);
    if (idx < 0) throw StateError('Shift not found');
    _shifts[idx] = _shifts[idx].copyWith(
      status: ShiftStatus.completed,
      checkOutAt: recordedAt ?? DateTime.now(),
      checkOutMethod: AttendanceMethod.manual,
    );
    _notifyManagers(
      'shift_checkout',
      '${profile.name} ended shift',
      'Manual check-out recorded. Location sharing stopped.',
    );
  }

  @override
  Future<void> logAttendanceExport({
    required DateTime from,
    required DateTime to,
    required int rowCount,
  }) async {
    _addAudit('attendance_csv_export', 'attendance',
        '${TimeUtils.formatDate(from)}..${TimeUtils.formatDate(to)}', {
      'row_count': rowCount,
    });
  }

  @override
  Future<PingRequest> pingStaff(String staffId) async {
    final staff = _profiles[staffId];
    if (staff == null || !staff.active) {
      throw StateError('Active staff member not found.');
    }
    if (!staff.hasConsented) {
      throw StateError('${staff.name} has not completed location consent yet.');
    }
    final activeShift = _shifts.where(
      (s) => s.staffId == staffId && s.isActive,
    );
    if (activeShift.isEmpty) {
      throw StateError('${staff.name} is not currently on an active shift.');
    }

    // Enforce 60-second rate limit per staff member
    final cutoff = DateTime.now().subtract(const Duration(seconds: 60));
    final recent = _pings.where(
      (p) => p.staffId == staffId && p.createdAt.isAfter(cutoff),
    );
    if (recent.isNotEmpty) {
      throw StateError(
        'Rate limit: wait 60 seconds before pinging ${staff.name} again.',
      );
    }

    final now = DateTime.now();
    // Simulate realistic failure when device location service is off
    if (!staff.deviceHealth.locationServiceEnabled) {
      final failedPing = PingRequest(
        id: _uuid.v4(),
        teamId: _team.id,
        staffId: staffId,
        requestedBy: _currentUserId ?? 'mgr-1',
        status: PingStatus.locationOff,
        errorDetail: 'Location services turned off on staff phone',
        createdAt: now,
        answeredAt: now,
      );
      _pings.insert(0, failedPing);
      _addAudit('ping_requested', 'profile', staffId, {
        'ping_id': failedPing.id,
        'status': failedPing.status.dbValue,
      });
      return failedPing;
    }

    final rng = math.Random();
    final baseLat = staff.lastLat ?? 30.0200;
    final baseLng = staff.lastLng ?? 31.2300;
    final point = _recordPoint(
      staffId: staffId,
      shiftId: activeShift.first.id,
      lat: baseLat + (rng.nextDouble() - 0.5) * 0.002,
      lng: baseLng + (rng.nextDouble() - 0.5) * 0.002,
      accuracyM: 10 + rng.nextInt(18).toDouble(),
      batteryPct: staff.lastBatteryPct ?? 75,
      source: LocationSource.ping,
      isMock: staff.lastIsMock,
      requestedBy: _currentUserId ?? 'mgr-1',
      recordedAt: now,
    );

    final ping = PingRequest(
      id: _uuid.v4(),
      teamId: _team.id,
      staffId: staffId,
      requestedBy: _currentUserId ?? 'mgr-1',
      status: PingStatus.answered,
      locationPointId: point.id,
      createdAt: now,
      answeredAt: now,
    );
    _pings.insert(0, ping);
    _addAudit('ping_requested', 'profile', staffId, {
      'ping_id': ping.id,
      'status': 'answered',
      'accuracy_m': point.accuracyM,
    });
    return ping;
  }

  @override
  Future<List<PingRequest>> pingAllOnShift() async {
    final activeStaffIds = _shifts
        .where((s) => s.isActive)
        .map((s) => s.staffId)
        .toSet();
    final created = <PingRequest>[];
    for (final staffId in activeStaffIds) {
      try {
        created.add(await pingStaff(staffId));
      } catch (_) {
        // Skip rate-limited or non-consented staff in bulk ping
      }
    }
    _addAudit('ping_all_on_shift', 'team', _team.id, {
      'pinged_count': created.length,
    });
    return created;
  }

  @override
  Future<List<PingRequest>> getRecentPings({String? staffId}) async {
    final list = staffId == null
        ? _pings
        : _pings.where((p) => p.staffId == staffId).toList();
    return List.unmodifiable(list);
  }

  @override
  Future<void> submitPingResponse({
    required String pingId,
    required PingStatus status,
    double? lat,
    double? lng,
    double? accuracyM,
    int? batteryPct,
    bool isMock = false,
    DateTime? recordedAt,
    String? errorDetail,
  }) async {
    final idx = _pings.indexWhere((p) => p.id == pingId);
    if (idx < 0) return;
    final ping = _pings[idx];
    String? pointId;
    if (status == PingStatus.answered && lat != null && lng != null) {
      final activeShift = await getTodayShiftForStaff(ping.staffId);
      if (activeShift == null || !activeShift.isActive) {
        _pings[idx] = ping.copyWith(
          status: PingStatus.outsideShift,
          errorDetail: 'Not on active shift',
          answeredAt: DateTime.now(),
        );
        return;
      }
      final pt = _recordPoint(
        staffId: ping.staffId,
        shiftId: activeShift.id,
        lat: lat,
        lng: lng,
        accuracyM: accuracyM ?? 20,
        batteryPct: batteryPct,
        source: LocationSource.ping,
        isMock: isMock,
        requestedBy: ping.requestedBy,
        recordedAt: recordedAt,
      );
      pointId = pt.id;
    }
    _pings[idx] = ping.copyWith(
      status: status,
      locationPointId: pointId,
      errorDetail: errorDetail,
      answeredAt: DateTime.now(),
    );
  }

  @override
  Future<void> submitLocationPoint({
    required double lat,
    required double lng,
    required double accuracyM,
    int? batteryPct,
    LocationSource source = LocationSource.periodic,
    bool isMock = false,
    DateTime? recordedAt,
  }) async {
    final profile = _currentProfile;
    if (!profile.hasConsented) {
      throw StateError('Consent required before sharing location.');
    }
    final activeShift = await getTodayShiftForStaff(profile.id);
    if (activeShift == null || !activeShift.isActive) {
      throw StateError('Cannot share location outside an active shift.');
    }
    _recordPoint(
      staffId: profile.id,
      shiftId: activeShift.id,
      lat: lat,
      lng: lng,
      accuracyM: accuracyM,
      batteryPct: batteryPct,
      source: source,
      isMock: isMock,
      recordedAt: recordedAt,
    );
  }

  @override
  Future<void> notifyLowBatteryPause(int batteryPct) async {
    final p = _currentProfile;
    _profiles[p.id] = p.copyWith(lastBatteryPct: batteryPct);
    _notifyManagers(
      'low_battery_pause',
      'Tracking paused (low battery)',
      '${p.name} periodic tracking paused at $batteryPct% battery.',
      {'staff_id': p.id, 'battery_pct': batteryPct},
    );
  }

  @override
  Future<List<LocationPoint>> getLocationHistory({
    required String staffId,
    int limit = 100,
  }) async {
    return _locationPoints
        .where((p) => p.staffId == staffId)
        .take(limit)
        .toList();
  }

  @override
  Future<List<Visit>> getVisits({String? staffId}) async {
    final list = staffId == null
        ? List<Visit>.from(_visits)
        : _visits.where((v) => v.staffId == staffId).toList();
    list.sort((a, b) => a.scheduledStart.compareTo(b.scheduledStart));
    return list;
  }

  @override
  Future<Visit> createVisit({
    required String staffId,
    required String patientRef,
    required String area,
    String? addressNote,
    required DateTime scheduledStart,
    required DateTime scheduledEnd,
    required VisitPriority priority,
  }) async {
    final visit = Visit(
      id: _uuid.v4(),
      teamId: _team.id,
      staffId: staffId,
      patientRef: patientRef.trim(),
      area: area.trim(),
      addressNote: addressNote?.trim().isEmpty == true ? null : addressNote?.trim(),
      scheduledStart: scheduledStart,
      scheduledEnd: scheduledEnd,
      priority: priority,
      status: VisitStatus.assigned,
    );
    _visits.add(visit);
    _notifications.insert(
      0,
      AppNotification(
        id: _uuid.v4(),
        teamId: _team.id,
        userId: staffId,
        type: 'visit_assigned',
        title: 'New visit assigned: ${visit.patientRef}',
        body: '${visit.area} (${TimeUtils.formatHm(scheduledStart)}–${TimeUtils.formatHm(scheduledEnd)})',
        createdAt: DateTime.now(),
      ),
    );
    _addAudit('visit_created', 'visit', visit.id, {
      'patient_ref': visit.patientRef,
      'staff_id': staffId,
    });
    return visit;
  }

  @override
  Future<void> updateVisitStatus({
    required String visitId,
    required VisitStatus status,
    String? cancelReason,
    double? lat,
    double? lng,
    double? accuracyM,
    int? batteryPct,
    bool isMock = false,
    DateTime? recordedAt,
  }) async {
    final idx = _visits.indexWhere((v) => v.id == visitId);
    if (idx < 0) throw StateError('Visit not found');
    if (status == VisitStatus.cancelled &&
        (cancelReason == null || cancelReason.trim().length < 3)) {
      throw StateError('A cancellation reason is required.');
    }

    final visit = _visits[idx];
    final actor = _currentProfile;
    final ts = recordedAt ?? DateTime.now();

    if (lat != null && lng != null && actor.role == UserRole.staff) {
      final activeShift = await getTodayShiftForStaff(actor.id);
      if (activeShift != null && activeShift.isActive && actor.hasConsented) {
        _recordPoint(
          staffId: actor.id,
          shiftId: activeShift.id,
          lat: lat,
          lng: lng,
          accuracyM: accuracyM ?? 20,
          batteryPct: batteryPct,
          source: LocationSource.visitEvent,
          isMock: isMock,
          recordedAt: ts,
        );
      }
    }

    final updatedHistory = [
      ...visit.statusHistory,
      VisitStatusEntry(
        status: status,
        at: ts,
        by: actor.id,
        lat: lat,
        lng: lng,
        note: cancelReason?.trim(),
      ),
    ];

    _visits[idx] = visit.copyWith(
      status: status,
      cancelReason: status == VisitStatus.cancelled
          ? cancelReason!.trim()
          : visit.cancelReason,
      statusHistory: updatedHistory,
    );

    if (status == VisitStatus.completed || status == VisitStatus.cancelled) {
      _notifyManagers(
        'visit_${status.dbValue}',
        'Visit ${visit.patientRef} ${status.label.toLowerCase()}',
        '${actor.name} marked visit in ${visit.area} as ${status.label}'
            '${status == VisitStatus.cancelled ? ' (${cancelReason!.trim()})' : ''}.',
        {'visit_id': visit.id, 'staff_id': visit.staffId},
      );
    }
  }

  @override
  Future<List<AppNotification>> getNotifications() async {
    if (_currentUserId == null) return const [];
    return _notifications
        .where((n) => n.userId == _currentUserId)
        .toList();
  }

  @override
  Future<void> markNotificationRead(String notificationId) async {
    final idx = _notifications.indexWhere((n) => n.id == notificationId);
    if (idx >= 0) {
      _notifications[idx] = _notifications[idx].copyWith(readAt: DateTime.now());
    }
  }

  @override
  Future<void> markAllNotificationsRead() async {
    final now = DateTime.now();
    for (var i = 0; i < _notifications.length; i++) {
      if (_notifications[i].userId == _currentUserId &&
          _notifications[i].isUnread) {
        _notifications[i] = _notifications[i].copyWith(readAt: now);
      }
    }
  }

  @override
  Future<List<AuditLogEntry>> getAuditLogs({int limit = 150}) async =>
      _auditLogs.take(limit).toList();
}
