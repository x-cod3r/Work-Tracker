import '../models/enums.dart';
import '../models/models.dart';

/// Backend-agnostic repository contract (implemented by Supabase and Demo modes).
abstract class WorkTrackerRepository {
  bool get isDemoMode;

  // --- Auth & Session ---
  Future<UserProfile?> getCurrentProfile();
  Future<UserProfile> signIn({
    required String email,
    required String password,
    required String deviceId,
    String? fcmToken,
  });
  Future<void> signOut();
  Future<void> recordConsent(String consentVersion);
  Future<void> updateDeviceHealth(DeviceHealth health);
  Future<void> syncFcmToken(String fcmToken);

  /// Emits when the current user's active device_id changes on the server
  /// (used to auto-sign-out the previous phone on new-device sign-in).
  Stream<String?> watchActiveDeviceId(String userId);

  // --- Team, HQ & Settings ---
  Future<Team> getTeam();
  Future<Team> updateTeam(Team updated);
  Future<List<HqLocation>> getHqLocations();
  Future<HqLocation> saveHqLocation(HqLocation hq);
  Future<List<ShiftTemplate>> getShiftTemplates();
  Future<ShiftTemplate> createShiftTemplate({
    required String name,
    required String startTime,
    required String endTime,
  });

  // --- Staff Management ---
  Future<List<UserProfile>> getTeamStaff();
  Future<StaffCreationResult> createStaffAccount({
    required String name,
    required String email,
    String? phone,
    String? password,
  });
  Future<void> setStaffActive(String staffId, bool active);
  Future<void> resetStaffDevice(String staffId);

  // --- Shifts & Attendance ---
  Future<List<Shift>> getShifts({DateTime? from, DateTime? to});
  Future<Shift?> getTodayShiftForStaff(String staffId);
  Future<Shift> createShift({
    required String staffId,
    String? templateId,
    required DateTime shiftDate,
    required DateTime plannedStart,
    required DateTime plannedEnd,
    bool? periodicTrackingEnabled,
    int? periodicIntervalMin,
  });
  Future<void> overrideShift({
    required String shiftId,
    required ShiftStatus status,
    required String reason,
    DateTime? checkInAt,
    DateTime? checkOutAt,
  });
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
  });
  Future<Map<String, dynamic>> manualCheckIn({
    required String shiftId,
    required String hqId,
    required double lat,
    required double lng,
    required double accuracyM,
    int? batteryPct,
    bool isMock = false,
    DateTime? recordedAt,
  });
  Future<void> endShift({required String shiftId, DateTime? recordedAt});
  Future<void> logAttendanceExport({
    required DateTime from,
    required DateTime to,
    required int rowCount,
  });

  // --- Location & Ping ---
  Future<PingRequest> pingStaff(String staffId);
  Future<List<PingRequest>> pingAllOnShift();
  Future<List<PingRequest>> getRecentPings({String? staffId});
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
  });
  Future<void> submitLocationPoint({
    required double lat,
    required double lng,
    required double accuracyM,
    int? batteryPct,
    LocationSource source = LocationSource.periodic,
    bool isMock = false,
    DateTime? recordedAt,
  });
  Future<void> notifyLowBatteryPause(int batteryPct);
  Future<List<LocationPoint>> getLocationHistory({
    required String staffId,
    int limit = 100,
  });

  // --- Home Visits ---
  Future<List<Visit>> getVisits({String? staffId});
  Future<Visit> createVisit({
    required String staffId,
    required String patientRef,
    required String area,
    String? addressNote,
    required DateTime scheduledStart,
    required DateTime scheduledEnd,
    required VisitPriority priority,
  });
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
  });

  // --- Notifications & Audit ---
  Future<List<AppNotification>> getNotifications();
  Future<void> markNotificationRead(String notificationId);
  Future<void> markAllNotificationsRead();
  Future<List<AuditLogEntry>> getAuditLogs({int limit = 150});
}
