import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../domain/repositories/work_tracker_repository.dart';

/// Production implementation backed by Supabase Auth, Postgres RPCs, Realtime,
/// and Deno Edge Functions (Free tier + FCM push).
class SupabaseWorkTrackerRepository implements WorkTrackerRepository {
  SupabaseWorkTrackerRepository(this._client);

  final SupabaseClient _client;

  @override
  bool get isDemoMode => false;

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw StateError('Not signed in');
    return id;
  }

  @override
  Future<UserProfile?> getCurrentProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final row = await _client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    if (row == null) return null;
    return UserProfile.fromMap(row);
  }

  @override
  Future<UserProfile> signIn({
    required String email,
    required String password,
    required String deviceId,
    String? fcmToken,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await _client.rpc(
      'register_device',
      params: {
        'p_device_id': deviceId,
        'p_fcm_token': fcmToken,
      },
    );
    final profile = await getCurrentProfile();
    if (profile == null || !profile.active) {
      await _client.auth.signOut();
      throw StateError('Account is inactive or has no profile.');
    }
    return profile;
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  @override
  Future<void> recordConsent(String consentVersion) async {
    await _client.rpc(
      'record_consent',
      params: {'p_consent_version': consentVersion},
    );
  }

  @override
  Future<void> updateDeviceHealth(DeviceHealth health) async {
    await _client.rpc(
      'update_device_health',
      params: {'p_health': health.toMap()},
    );
  }

  @override
  Future<void> syncFcmToken(String fcmToken) async {
    final profile = await getCurrentProfile();
    if (profile?.deviceId == null) return;
    await _client.rpc(
      'register_device',
      params: {
        'p_device_id': profile!.deviceId!,
        'p_fcm_token': fcmToken,
      },
    );
  }

  @override
  Stream<String?> watchActiveDeviceId(String userId) {
    return _client
        .from('profiles')
        .stream(primaryKey: ['id'])
        .eq('id', userId)
        .map((rows) => rows.isEmpty ? null : rows.first['device_id']?.toString());
  }

  @override
  Future<Team> getTeam() async {
    final profile = await getCurrentProfile();
    final row = await _client
        .from('teams')
        .select()
        .eq('id', profile!.teamId)
        .single();
    return Team.fromMap(row);
  }

  @override
  Future<Team> updateTeam(Team updated) async {
    final row = await _client
        .from('teams')
        .update(updated.toUpdateMap())
        .eq('id', updated.id)
        .select()
        .single();
    return Team.fromMap(row);
  }

  @override
  Future<List<HqLocation>> getHqLocations() async {
    final rows = await _client
        .from('hq_locations')
        .select()
        .order('created_at', ascending: true);
    return rows.map<HqLocation>((r) => HqLocation.fromMap(r)).toList();
  }

  @override
  Future<HqLocation> saveHqLocation(HqLocation hq) async {
    final payload = {
      'team_id': hq.teamId,
      'name': hq.name,
      'lat': hq.lat,
      'lng': hq.lng,
      'radius_m': hq.radiusM,
      'wifi_ssids': hq.wifiSsids,
      'active': hq.active,
    };
    final Map<String, dynamic> row;
    if (hq.id.isEmpty) {
      row = await _client.from('hq_locations').insert(payload).select().single();
    } else {
      row = await _client
          .from('hq_locations')
          .update(payload)
          .eq('id', hq.id)
          .select()
          .single();
    }
    return HqLocation.fromMap(row);
  }

  @override
  Future<List<ShiftTemplate>> getShiftTemplates() async {
    final rows = await _client
        .from('shift_templates')
        .select()
        .order('start_time', ascending: true);
    return rows.map<ShiftTemplate>((r) => ShiftTemplate.fromMap(r)).toList();
  }

  @override
  Future<ShiftTemplate> createShiftTemplate({
    required String name,
    required String startTime,
    required String endTime,
  }) async {
    final profile = await getCurrentProfile();
    final row = await _client
        .from('shift_templates')
        .insert({
          'team_id': profile!.teamId,
          'name': name,
          'start_time': startTime,
          'end_time': endTime,
        })
        .select()
        .single();
    return ShiftTemplate.fromMap(row);
  }

  @override
  Future<List<UserProfile>> getTeamStaff() async {
    final rows = await _client
        .from('profiles')
        .select()
        .eq('role', 'staff')
        .order('name', ascending: true);
    return rows.map<UserProfile>((r) => UserProfile.fromMap(r)).toList();
  }

  @override
  Future<StaffCreationResult> createStaffAccount({
    required String name,
    required String email,
    String? phone,
    String? password,
  }) async {
    final res = await _client.functions.invoke(
      'create-staff-account',
      body: {
        'name': name,
        'email': email,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        if (password != null && password.isNotEmpty) 'password': password,
      },
    );
    if (res.status >= 400) {
      final err = res.data is Map ? res.data['error'] : res.data;
      throw StateError(err?.toString() ?? 'Failed to create staff account');
    }
    final data = Map<String, dynamic>.from(res.data as Map);
    return StaffCreationResult(
      userId: data['user_id'].toString(),
      email: data['email'].toString(),
      temporaryPassword: data['temporary_password'].toString(),
    );
  }

  @override
  Future<void> setStaffActive(String staffId, bool active) async {
    await _client.from('profiles').update({'active': active}).eq('id', staffId);
  }

  @override
  Future<void> resetStaffDevice(String staffId) async {
    await _client
        .from('profiles')
        .update({'device_id': null, 'fcm_token': null})
        .eq('id', staffId);
  }

  @override
  Future<List<Shift>> getShifts({DateTime? from, DateTime? to}) async {
    var query = _client.from('shifts').select();
    if (from != null) {
      query = query.gte('shift_date', from.toIso8601String().substring(0, 10));
    }
    if (to != null) {
      query = query.lte('shift_date', to.toIso8601String().substring(0, 10));
    }
    final rows = await query.order('planned_start', ascending: false);
    return rows.map<Shift>((r) => Shift.fromMap(r)).toList();
  }

  @override
  Future<Shift?> getTodayShiftForStaff(String staffId) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final rows = await _client
        .from('shifts')
        .select()
        .eq('staff_id', staffId)
        .gte('shift_date', today)
        .order('planned_start', ascending: true)
        .limit(1);
    if (rows.isEmpty) return null;
    return Shift.fromMap(rows.first);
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
    final profile = await getCurrentProfile();
    final row = await _client
        .from('shifts')
        .insert({
          'team_id': profile!.teamId,
          'staff_id': staffId,
          'template_id': templateId,
          'shift_date': shiftDate.toIso8601String().substring(0, 10),
          'planned_start': plannedStart.toUtc().toIso8601String(),
          'planned_end': plannedEnd.toUtc().toIso8601String(),
          'periodic_tracking_enabled': periodicTrackingEnabled,
          'periodic_interval_min': periodicIntervalMin,
        })
        .select()
        .single();
    return Shift.fromMap(row);
  }

  @override
  Future<void> overrideShift({
    required String shiftId,
    required ShiftStatus status,
    required String reason,
    DateTime? checkInAt,
    DateTime? checkOutAt,
  }) async {
    await _client.rpc(
      'override_shift',
      params: {
        'p_shift_id': shiftId,
        'p_status': status.dbValue,
        'p_reason': reason,
        'p_check_in_at': checkInAt?.toUtc().toIso8601String(),
        'p_check_out_at': checkOutAt?.toUtc().toIso8601String(),
      },
    );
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
    final res = await _client.rpc(
      'process_geofence_event',
      params: {
        'p_hq_id': hqId,
        'p_event': event.dbValue,
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy_m': accuracyM,
        'p_battery_pct': batteryPct,
        'p_is_mock': isMock,
        'p_wifi_matched': wifiMatched,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
    return Map<String, dynamic>.from(res as Map);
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
    final res = await _client.rpc(
      'manual_check_in',
      params: {
        'p_shift_id': shiftId,
        'p_hq_id': hqId,
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy_m': accuracyM,
        'p_battery_pct': batteryPct,
        'p_is_mock': isMock,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<void> endShift({required String shiftId, DateTime? recordedAt}) async {
    await _client.rpc(
      'end_shift',
      params: {
        'p_shift_id': shiftId,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
  }

  @override
  Future<void> logAttendanceExport({
    required DateTime from,
    required DateTime to,
    required int rowCount,
  }) async {
    await _client.rpc(
      'log_attendance_export',
      params: {
        'p_from': from.toIso8601String().substring(0, 10),
        'p_to': to.toIso8601String().substring(0, 10),
        'p_row_count': rowCount,
      },
    );
  }

  @override
  Future<PingRequest> pingStaff(String staffId) async {
    final res = await _client.functions.invoke(
      'ping-staff',
      body: {'staff_id': staffId},
    );
    if (res.status >= 400) {
      final err = res.data is Map ? res.data['error'] : res.data;
      throw StateError(err?.toString() ?? 'Ping request failed');
    }
    final data = Map<String, dynamic>.from(res.data as Map);
    return PingRequest.fromMap(Map<String, dynamic>.from(data['ping'] as Map));
  }

  @override
  Future<List<PingRequest>> pingAllOnShift() async {
    final res = await _client.functions.invoke('ping-all-on-shift');
    if (res.status >= 400) {
      final err = res.data is Map ? res.data['error'] : res.data;
      throw StateError(err?.toString() ?? 'Bulk ping failed');
    }
    return getRecentPings();
  }

  @override
  Future<List<PingRequest>> getRecentPings({String? staffId}) async {
    var query = _client.from('ping_requests').select();
    if (staffId != null) {
      query = query.eq('staff_id', staffId);
    }
    final rows = await query.order('created_at', ascending: false).limit(60);
    return rows.map<PingRequest>((r) => PingRequest.fromMap(r)).toList();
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
    await _client.rpc(
      'submit_ping_response',
      params: {
        'p_ping_id': pingId,
        'p_status': status.dbValue,
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy_m': accuracyM,
        'p_battery_pct': batteryPct,
        'p_is_mock': isMock,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
        'p_error_detail': errorDetail,
      },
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
    await _client.rpc(
      'submit_location_point',
      params: {
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy_m': accuracyM,
        'p_battery_pct': batteryPct,
        'p_source': source.dbValue,
        'p_is_mock': isMock,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
  }

  @override
  Future<void> notifyLowBatteryPause(int batteryPct) async {
    await _client.rpc(
      'notify_low_battery_pause',
      params: {'p_battery_pct': batteryPct},
    );
  }

  @override
  Future<List<LocationPoint>> getLocationHistory({
    required String staffId,
    int limit = 100,
  }) async {
    final rows = await _client
        .from('location_points')
        .select()
        .eq('staff_id', staffId)
        .order('recorded_at', ascending: false)
        .limit(limit);
    return rows.map<LocationPoint>((r) => LocationPoint.fromMap(r)).toList();
  }

  @override
  Future<List<Visit>> getVisits({String? staffId}) async {
    var query = _client.from('visits').select();
    if (staffId != null) {
      query = query.eq('staff_id', staffId);
    }
    final rows = await query.order('scheduled_start', ascending: true);
    return rows.map<Visit>((r) => Visit.fromMap(r)).toList();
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
    final profile = await getCurrentProfile();
    final row = await _client
        .from('visits')
        .insert({
          'team_id': profile!.teamId,
          'staff_id': staffId,
          'patient_ref': patientRef,
          'area': area,
          'address_note': addressNote,
          'scheduled_start': scheduledStart.toUtc().toIso8601String(),
          'scheduled_end': scheduledEnd.toUtc().toIso8601String(),
          'priority': priority.dbValue,
          'created_by': _uid,
        })
        .select()
        .single();
    return Visit.fromMap(row);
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
    await _client.rpc(
      'update_visit_status',
      params: {
        'p_visit_id': visitId,
        'p_status': status.dbValue,
        'p_cancel_reason': cancelReason,
        'p_lat': lat,
        'p_lng': lng,
        'p_accuracy_m': accuracyM,
        'p_battery_pct': batteryPct,
        'p_is_mock': isMock,
        'p_recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      },
    );
  }

  @override
  Future<List<AppNotification>> getNotifications() async {
    final rows = await _client
        .from('notifications')
        .select()
        .eq('user_id', _uid)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map<AppNotification>((r) => AppNotification.fromMap(r)).toList();
  }

  @override
  Future<void> markNotificationRead(String notificationId) async {
    await _client
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', notificationId);
  }

  @override
  Future<void> markAllNotificationsRead() async {
    await _client
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('user_id', _uid)
        .isFilter('read_at', null);
  }

  @override
  Future<List<AuditLogEntry>> getAuditLogs({int limit = 150}) async {
    final rows = await _client
        .from('audit_log')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map<AuditLogEntry>((r) => AuditLogEntry.fromMap(r)).toList();
  }
}
