import 'enums.dart';

DateTime? _parseDt(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}

double? _parseDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

class Team {
  const Team({
    required this.id,
    required this.name,
    this.managerId,
    this.lateThresholdMin = 15,
    this.checkinWindowBeforeMin = 60,
    this.hqExitCheckoutWindowMin = 30,
    this.defaultPeriodicTracking = false,
    this.defaultPeriodicIntervalMin = 15,
    this.lowBatteryThresholdPct = 15,
    this.locationRetentionDays = 90,
    this.allowVisitAddressNotes = true,
  });

  final String id;
  final String name;
  final String? managerId;
  final int lateThresholdMin;
  final int checkinWindowBeforeMin;
  final int hqExitCheckoutWindowMin;
  final bool defaultPeriodicTracking;
  final int defaultPeriodicIntervalMin;
  final int lowBatteryThresholdPct;
  final int locationRetentionDays;
  final bool allowVisitAddressNotes;

  factory Team.fromMap(Map<String, dynamic> m) => Team(
        id: m['id'].toString(),
        name: m['name'].toString(),
        managerId: m['manager_id']?.toString(),
        lateThresholdMin: (m['late_threshold_min'] as num?)?.toInt() ?? 15,
        checkinWindowBeforeMin:
            (m['checkin_window_before_min'] as num?)?.toInt() ?? 60,
        hqExitCheckoutWindowMin:
            (m['hq_exit_checkout_window_min'] as num?)?.toInt() ?? 30,
        defaultPeriodicTracking: m['default_periodic_tracking'] == true,
        defaultPeriodicIntervalMin:
            (m['default_periodic_interval_min'] as num?)?.toInt() ?? 15,
        lowBatteryThresholdPct:
            (m['low_battery_threshold_pct'] as num?)?.toInt() ?? 15,
        locationRetentionDays:
            (m['location_retention_days'] as num?)?.toInt() ?? 90,
        allowVisitAddressNotes: m['allow_visit_address_notes'] != false,
      );

  Team copyWith({
    String? name,
    int? lateThresholdMin,
    int? checkinWindowBeforeMin,
    int? hqExitCheckoutWindowMin,
    bool? defaultPeriodicTracking,
    int? defaultPeriodicIntervalMin,
    int? lowBatteryThresholdPct,
    int? locationRetentionDays,
    bool? allowVisitAddressNotes,
  }) =>
      Team(
        id: id,
        name: name ?? this.name,
        managerId: managerId,
        lateThresholdMin: lateThresholdMin ?? this.lateThresholdMin,
        checkinWindowBeforeMin:
            checkinWindowBeforeMin ?? this.checkinWindowBeforeMin,
        hqExitCheckoutWindowMin:
            hqExitCheckoutWindowMin ?? this.hqExitCheckoutWindowMin,
        defaultPeriodicTracking:
            defaultPeriodicTracking ?? this.defaultPeriodicTracking,
        defaultPeriodicIntervalMin:
            defaultPeriodicIntervalMin ?? this.defaultPeriodicIntervalMin,
        lowBatteryThresholdPct:
            lowBatteryThresholdPct ?? this.lowBatteryThresholdPct,
        locationRetentionDays:
            locationRetentionDays ?? this.locationRetentionDays,
        allowVisitAddressNotes:
            allowVisitAddressNotes ?? this.allowVisitAddressNotes,
      );

  Map<String, dynamic> toUpdateMap() => {
        'name': name,
        'late_threshold_min': lateThresholdMin,
        'checkin_window_before_min': checkinWindowBeforeMin,
        'hq_exit_checkout_window_min': hqExitCheckoutWindowMin,
        'default_periodic_tracking': defaultPeriodicTracking,
        'default_periodic_interval_min': defaultPeriodicIntervalMin,
        'low_battery_threshold_pct': lowBatteryThresholdPct,
        'location_retention_days': locationRetentionDays,
        'allow_visit_address_notes': allowVisitAddressNotes,
      };
}

class DeviceHealth {
  const DeviceHealth({
    this.locationServiceEnabled = true,
    this.locationPermissionGranted = true,
    this.backgroundLocationGranted = false,
    this.notificationsGranted = true,
    this.batteryOptimizationIgnored = false,
    this.updatedAt,
  });

  final bool locationServiceEnabled;
  final bool locationPermissionGranted;
  final bool backgroundLocationGranted;
  final bool notificationsGranted;
  final bool batteryOptimizationIgnored;
  final DateTime? updatedAt;

  bool get needsAttention =>
      !locationServiceEnabled || !locationPermissionGranted;

  factory DeviceHealth.fromMap(Map<String, dynamic>? m) {
    if (m == null || m.isEmpty) return const DeviceHealth();
    return DeviceHealth(
      locationServiceEnabled: m['location_service_enabled'] != false,
      locationPermissionGranted: m['location_permission_granted'] != false,
      backgroundLocationGranted: m['background_location_granted'] == true,
      notificationsGranted: m['notifications_granted'] != false,
      batteryOptimizationIgnored: m['battery_optimization_ignored'] == true,
      updatedAt: _parseDt(m['updated_at']),
    );
  }

  Map<String, dynamic> toMap() => {
        'location_service_enabled': locationServiceEnabled,
        'location_permission_granted': locationPermissionGranted,
        'background_location_granted': backgroundLocationGranted,
        'notifications_granted': notificationsGranted,
        'battery_optimization_ignored': batteryOptimizationIgnored,
      };
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.teamId,
    required this.name,
    required this.email,
    required this.role,
    this.phone,
    this.active = true,
    this.deviceId,
    this.deviceUpdatedAt,
    this.fcmToken,
    this.consentAt,
    this.consentVersion,
    this.lastLat,
    this.lastLng,
    this.lastAccuracyM,
    this.lastLocationAt,
    this.lastBatteryPct,
    this.lastIsMock = false,
    this.lastImpossibleTravel = false,
    this.deviceHealth = const DeviceHealth(),
  });

  final String id;
  final String teamId;
  final String name;
  final String? phone;
  final String email;
  final UserRole role;
  final bool active;
  final String? deviceId;
  final DateTime? deviceUpdatedAt;
  final String? fcmToken;
  final DateTime? consentAt;
  final String? consentVersion;
  final double? lastLat;
  final double? lastLng;
  final double? lastAccuracyM;
  final DateTime? lastLocationAt;
  final int? lastBatteryPct;
  final bool lastIsMock;
  final bool lastImpossibleTravel;
  final DeviceHealth deviceHealth;

  bool get hasConsented => consentAt != null;
  bool get hasLocation => lastLat != null && lastLng != null;
  bool get hasSpoofingFlag => lastIsMock || lastImpossibleTravel;
  bool get isLowBattery => lastBatteryPct != null && lastBatteryPct! <= 15;
  bool get needsAttention =>
      deviceHealth.needsAttention || hasSpoofingFlag || isLowBattery;

  factory UserProfile.fromMap(Map<String, dynamic> m) => UserProfile(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        name: m['name'].toString(),
        phone: m['phone']?.toString(),
        email: m['email'].toString(),
        role: UserRole.fromDb(m['role'].toString()),
        active: m['active'] != false,
        deviceId: m['device_id']?.toString(),
        deviceUpdatedAt: _parseDt(m['device_updated_at']),
        fcmToken: m['fcm_token']?.toString(),
        consentAt: _parseDt(m['consent_at']),
        consentVersion: m['consent_version']?.toString(),
        lastLat: _parseDouble(m['last_lat']),
        lastLng: _parseDouble(m['last_lng']),
        lastAccuracyM: _parseDouble(m['last_accuracy_m']),
        lastLocationAt: _parseDt(m['last_location_at']),
        lastBatteryPct: (m['last_battery_pct'] as num?)?.toInt(),
        lastIsMock: m['last_is_mock'] == true,
        lastImpossibleTravel: m['last_impossible_travel'] == true,
        deviceHealth: DeviceHealth.fromMap(
          m['device_health'] is Map
              ? Map<String, dynamic>.from(m['device_health'] as Map)
              : null,
        ),
      );

  UserProfile copyWith({
    String? name,
    String? phone,
    bool? active,
    String? deviceId,
    DateTime? deviceUpdatedAt,
    String? fcmToken,
    DateTime? consentAt,
    String? consentVersion,
    double? lastLat,
    double? lastLng,
    double? lastAccuracyM,
    DateTime? lastLocationAt,
    int? lastBatteryPct,
    bool? lastIsMock,
    bool? lastImpossibleTravel,
    DeviceHealth? deviceHealth,
  }) =>
      UserProfile(
        id: id,
        teamId: teamId,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        email: email,
        role: role,
        active: active ?? this.active,
        deviceId: deviceId ?? this.deviceId,
        deviceUpdatedAt: deviceUpdatedAt ?? this.deviceUpdatedAt,
        fcmToken: fcmToken ?? this.fcmToken,
        consentAt: consentAt ?? this.consentAt,
        consentVersion: consentVersion ?? this.consentVersion,
        lastLat: lastLat ?? this.lastLat,
        lastLng: lastLng ?? this.lastLng,
        lastAccuracyM: lastAccuracyM ?? this.lastAccuracyM,
        lastLocationAt: lastLocationAt ?? this.lastLocationAt,
        lastBatteryPct: lastBatteryPct ?? this.lastBatteryPct,
        lastIsMock: lastIsMock ?? this.lastIsMock,
        lastImpossibleTravel: lastImpossibleTravel ?? this.lastImpossibleTravel,
        deviceHealth: deviceHealth ?? this.deviceHealth,
      );
}

class HqLocation {
  const HqLocation({
    required this.id,
    required this.teamId,
    required this.name,
    required this.lat,
    required this.lng,
    this.radiusM = 500,
    this.wifiSsids = const [],
    this.active = true,
  });

  final String id;
  final String teamId;
  final String name;
  final double lat;
  final double lng;
  final int radiusM;
  final List<String> wifiSsids;
  final bool active;

  factory HqLocation.fromMap(Map<String, dynamic> m) => HqLocation(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        name: m['name'].toString(),
        lat: _parseDouble(m['lat']) ?? 29.9602,
        lng: _parseDouble(m['lng']) ?? 31.2569,
        radiusM: (m['radius_m'] as num?)?.toInt() ?? 500,
        wifiSsids: (m['wifi_ssids'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        active: m['active'] != false,
      );

  HqLocation copyWith({
    String? name,
    double? lat,
    double? lng,
    int? radiusM,
    List<String>? wifiSsids,
    bool? active,
  }) =>
      HqLocation(
        id: id,
        teamId: teamId,
        name: name ?? this.name,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        radiusM: radiusM ?? this.radiusM,
        wifiSsids: wifiSsids ?? this.wifiSsids,
        active: active ?? this.active,
      );
}

class ShiftTemplate {
  const ShiftTemplate({
    required this.id,
    required this.teamId,
    required this.name,
    required this.startTime,
    required this.endTime,
  });

  final String id;
  final String teamId;
  final String name;
  final String startTime; // HH:mm
  final String endTime; // HH:mm

  factory ShiftTemplate.fromMap(Map<String, dynamic> m) => ShiftTemplate(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        name: m['name'].toString(),
        startTime: m['start_time'].toString().substring(0, 5),
        endTime: m['end_time'].toString().substring(0, 5),
      );
}

class Shift {
  const Shift({
    required this.id,
    required this.teamId,
    required this.staffId,
    required this.shiftDate,
    required this.plannedStart,
    required this.plannedEnd,
    required this.status,
    this.templateId,
    this.checkInAt,
    this.checkInMethod,
    this.leftHqAt,
    this.checkOutAt,
    this.checkOutMethod,
    this.isLate = false,
    this.lateMinutes = 0,
    this.periodicTrackingEnabled,
    this.periodicIntervalMin,
    this.overrideReason,
    this.overrideBy,
  });

  final String id;
  final String teamId;
  final String staffId;
  final String? templateId;
  final DateTime shiftDate;
  final DateTime plannedStart;
  final DateTime plannedEnd;
  final DateTime? checkInAt;
  final AttendanceMethod? checkInMethod;
  final DateTime? leftHqAt;
  final DateTime? checkOutAt;
  final AttendanceMethod? checkOutMethod;
  final ShiftStatus status;
  final bool isLate;
  final int lateMinutes;
  final bool? periodicTrackingEnabled;
  final int? periodicIntervalMin;
  final String? overrideReason;
  final String? overrideBy;

  bool get isActive => status.isActive;

  factory Shift.fromMap(Map<String, dynamic> m) => Shift(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        staffId: m['staff_id'].toString(),
        templateId: m['template_id']?.toString(),
        shiftDate: _parseDt(m['shift_date']) ?? DateTime.now(),
        plannedStart: _parseDt(m['planned_start']) ?? DateTime.now(),
        plannedEnd: _parseDt(m['planned_end']) ?? DateTime.now(),
        checkInAt: _parseDt(m['check_in_at']),
        checkInMethod: AttendanceMethod.fromDb(m['check_in_method']?.toString()),
        leftHqAt: _parseDt(m['left_hq_at']),
        checkOutAt: _parseDt(m['check_out_at']),
        checkOutMethod:
            AttendanceMethod.fromDb(m['check_out_method']?.toString()),
        status: ShiftStatus.fromDb(m['status'].toString()),
        isLate: m['is_late'] == true,
        lateMinutes: (m['late_minutes'] as num?)?.toInt() ?? 0,
        periodicTrackingEnabled: m['periodic_tracking_enabled'] as bool?,
        periodicIntervalMin: (m['periodic_interval_min'] as num?)?.toInt(),
        overrideReason: m['override_reason']?.toString(),
        overrideBy: m['override_by']?.toString(),
      );

  Shift copyWith({
    ShiftStatus? status,
    DateTime? checkInAt,
    AttendanceMethod? checkInMethod,
    DateTime? leftHqAt,
    DateTime? checkOutAt,
    AttendanceMethod? checkOutMethod,
    bool? isLate,
    int? lateMinutes,
    bool? periodicTrackingEnabled,
    int? periodicIntervalMin,
    String? overrideReason,
    String? overrideBy,
  }) =>
      Shift(
        id: id,
        teamId: teamId,
        staffId: staffId,
        templateId: templateId,
        shiftDate: shiftDate,
        plannedStart: plannedStart,
        plannedEnd: plannedEnd,
        status: status ?? this.status,
        checkInAt: checkInAt ?? this.checkInAt,
        checkInMethod: checkInMethod ?? this.checkInMethod,
        leftHqAt: leftHqAt ?? this.leftHqAt,
        checkOutAt: checkOutAt ?? this.checkOutAt,
        checkOutMethod: checkOutMethod ?? this.checkOutMethod,
        isLate: isLate ?? this.isLate,
        lateMinutes: lateMinutes ?? this.lateMinutes,
        periodicTrackingEnabled:
            periodicTrackingEnabled ?? this.periodicTrackingEnabled,
        periodicIntervalMin: periodicIntervalMin ?? this.periodicIntervalMin,
        overrideReason: overrideReason ?? this.overrideReason,
        overrideBy: overrideBy ?? this.overrideBy,
      );
}

class VisitStatusEntry {
  const VisitStatusEntry({
    required this.status,
    required this.at,
    this.by,
    this.lat,
    this.lng,
    this.note,
  });

  final VisitStatus status;
  final DateTime at;
  final String? by;
  final double? lat;
  final double? lng;
  final String? note;

  factory VisitStatusEntry.fromMap(Map<String, dynamic> m) => VisitStatusEntry(
        status: VisitStatus.fromDb(m['status'].toString()),
        at: _parseDt(m['at']) ?? DateTime.now(),
        by: m['by']?.toString(),
        lat: _parseDouble(m['lat']),
        lng: _parseDouble(m['lng']),
        note: m['note']?.toString(),
      );
}

class Visit {
  const Visit({
    required this.id,
    required this.teamId,
    required this.staffId,
    required this.patientRef,
    required this.area,
    required this.scheduledStart,
    required this.scheduledEnd,
    required this.priority,
    required this.status,
    this.addressNote,
    this.cancelReason,
    this.statusHistory = const [],
  });

  final String id;
  final String teamId;
  final String staffId;
  final String patientRef;
  final String area;
  final String? addressNote;
  final DateTime scheduledStart;
  final DateTime scheduledEnd;
  final VisitPriority priority;
  final VisitStatus status;
  final String? cancelReason;
  final List<VisitStatusEntry> statusHistory;

  bool isOverdue({DateTime? now}) =>
      !status.isTerminal && (now ?? DateTime.now()).isAfter(scheduledEnd);

  factory Visit.fromMap(Map<String, dynamic> m) {
    final rawHist = m['status_history'];
    final history = <VisitStatusEntry>[];
    if (rawHist is List) {
      for (final item in rawHist) {
        if (item is Map) {
          history.add(
            VisitStatusEntry.fromMap(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return Visit(
      id: m['id'].toString(),
      teamId: m['team_id'].toString(),
      staffId: m['staff_id'].toString(),
      patientRef: m['patient_ref'].toString(),
      area: m['area'].toString(),
      addressNote: m['address_note']?.toString(),
      scheduledStart: _parseDt(m['scheduled_start']) ?? DateTime.now(),
      scheduledEnd: _parseDt(m['scheduled_end']) ?? DateTime.now(),
      priority: VisitPriority.fromDb(m['priority'].toString()),
      status: VisitStatus.fromDb(m['status'].toString()),
      cancelReason: m['cancel_reason']?.toString(),
      statusHistory: history,
    );
  }

  Visit copyWith({
    VisitStatus? status,
    String? cancelReason,
    List<VisitStatusEntry>? statusHistory,
  }) =>
      Visit(
        id: id,
        teamId: teamId,
        staffId: staffId,
        patientRef: patientRef,
        area: area,
        addressNote: addressNote,
        scheduledStart: scheduledStart,
        scheduledEnd: scheduledEnd,
        priority: priority,
        status: status ?? this.status,
        cancelReason: cancelReason ?? this.cancelReason,
        statusHistory: statusHistory ?? this.statusHistory,
      );
}

class LocationPoint {
  const LocationPoint({
    required this.id,
    required this.teamId,
    required this.staffId,
    required this.shiftId,
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.source,
    required this.recordedAt,
    required this.receivedAt,
    this.batteryPct,
    this.isMock = false,
    this.speedKmh,
    this.impossibleTravel = false,
    this.requestedBy,
  });

  final String id;
  final String teamId;
  final String staffId;
  final String shiftId;
  final double lat;
  final double lng;
  final double accuracyM;
  final int? batteryPct;
  final LocationSource source;
  final bool isMock;
  final double? speedKmh;
  final bool impossibleTravel;
  final String? requestedBy;
  final DateTime recordedAt;
  final DateTime receivedAt;

  factory LocationPoint.fromMap(Map<String, dynamic> m) => LocationPoint(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        staffId: m['staff_id'].toString(),
        shiftId: m['shift_id'].toString(),
        lat: _parseDouble(m['lat']) ?? 0,
        lng: _parseDouble(m['lng']) ?? 0,
        accuracyM: _parseDouble(m['accuracy_m']) ?? 0,
        batteryPct: (m['battery_pct'] as num?)?.toInt(),
        source: LocationSource.fromDb(m['source'].toString()),
        isMock: m['is_mock'] == true,
        speedKmh: _parseDouble(m['speed_kmh']),
        impossibleTravel: m['impossible_travel'] == true,
        requestedBy: m['requested_by']?.toString(),
        recordedAt: _parseDt(m['recorded_at']) ?? DateTime.now(),
        receivedAt: _parseDt(m['received_at']) ?? DateTime.now(),
      );
}

class PingRequest {
  const PingRequest({
    required this.id,
    required this.teamId,
    required this.staffId,
    required this.requestedBy,
    required this.status,
    required this.createdAt,
    this.locationPointId,
    this.errorDetail,
    this.answeredAt,
  });

  final String id;
  final String teamId;
  final String staffId;
  final String requestedBy;
  final PingStatus status;
  final String? locationPointId;
  final String? errorDetail;
  final DateTime createdAt;
  final DateTime? answeredAt;

  factory PingRequest.fromMap(Map<String, dynamic> m) => PingRequest(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        staffId: m['staff_id'].toString(),
        requestedBy: m['requested_by'].toString(),
        status: PingStatus.fromDb(m['status'].toString()),
        locationPointId: m['location_point_id']?.toString(),
        errorDetail: m['error_detail']?.toString(),
        createdAt: _parseDt(m['created_at']) ?? DateTime.now(),
        answeredAt: _parseDt(m['answered_at']),
      );

  PingRequest copyWith({
    PingStatus? status,
    String? locationPointId,
    String? errorDetail,
    DateTime? answeredAt,
  }) =>
      PingRequest(
        id: id,
        teamId: teamId,
        staffId: staffId,
        requestedBy: requestedBy,
        status: status ?? this.status,
        locationPointId: locationPointId ?? this.locationPointId,
        errorDetail: errorDetail ?? this.errorDetail,
        createdAt: createdAt,
        answeredAt: answeredAt ?? this.answeredAt,
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.teamId,
    required this.userId,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.data = const {},
    this.readAt,
  });

  final String id;
  final String teamId;
  final String userId;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isUnread => readAt == null;

  factory AppNotification.fromMap(Map<String, dynamic> m) => AppNotification(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        userId: m['user_id'].toString(),
        type: m['type'].toString(),
        title: m['title'].toString(),
        body: m['body'].toString(),
        data: m['data'] is Map
            ? Map<String, dynamic>.from(m['data'] as Map)
            : const {},
        readAt: _parseDt(m['read_at']),
        createdAt: _parseDt(m['created_at']) ?? DateTime.now(),
      );

  AppNotification copyWith({DateTime? readAt}) => AppNotification(
        id: id,
        teamId: teamId,
        userId: userId,
        type: type,
        title: title,
        body: body,
        data: data,
        readAt: readAt ?? this.readAt,
        createdAt: createdAt,
      );
}

class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.teamId,
    required this.action,
    required this.targetType,
    required this.createdAt,
    this.actorId,
    this.targetId,
    this.details = const {},
  });

  final String id;
  final String teamId;
  final String? actorId;
  final String action;
  final String targetType;
  final String? targetId;
  final Map<String, dynamic> details;
  final DateTime createdAt;

  factory AuditLogEntry.fromMap(Map<String, dynamic> m) => AuditLogEntry(
        id: m['id'].toString(),
        teamId: m['team_id'].toString(),
        actorId: m['actor_id']?.toString(),
        action: m['action'].toString(),
        targetType: m['target_type'].toString(),
        targetId: m['target_id']?.toString(),
        details: m['details'] is Map
            ? Map<String, dynamic>.from(m['details'] as Map)
            : const {},
        createdAt: _parseDt(m['created_at']) ?? DateTime.now(),
      );
}

class StaffCreationResult {
  const StaffCreationResult({
    required this.userId,
    required this.email,
    required this.temporaryPassword,
  });

  final String userId;
  final String email;
  final String temporaryPassword;
}
