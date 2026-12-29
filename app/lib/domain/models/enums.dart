enum UserRole {
  seniorManager('senior_manager', 'Senior Manager'),
  staff('staff', 'Field Staff');

  const UserRole(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static UserRole fromDb(String value) => UserRole.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => UserRole.staff,
      );
}

enum ShiftStatus {
  scheduled('scheduled', 'Scheduled'),
  checkedIn('checked_in', 'At HQ'),
  onShift('on_shift', 'In Field'),
  completed('completed', 'Completed'),
  absent('absent', 'Absent'),
  cancelled('cancelled', 'Cancelled');

  const ShiftStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isActive => this == checkedIn || this == onShift;

  static ShiftStatus fromDb(String value) => ShiftStatus.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => ShiftStatus.scheduled,
      );
}

enum AttendanceMethod {
  geofence('geofence', 'Geofence'),
  manual('manual', 'Manual GPS'),
  override('override', 'Manager Override');

  const AttendanceMethod(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static AttendanceMethod? fromDb(String? value) {
    if (value == null) return null;
    for (final item in AttendanceMethod.values) {
      if (item.dbValue == value) return item;
    }
    return null;
  }
}

enum VisitPriority {
  low('low', 'Low'),
  normal('normal', 'Normal'),
  high('high', 'High'),
  urgent('urgent', 'Urgent');

  const VisitPriority(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static VisitPriority fromDb(String value) => VisitPriority.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => VisitPriority.normal,
      );
}

enum VisitStatus {
  assigned('assigned', 'Assigned'),
  enRoute('en_route', 'En Route'),
  arrived('arrived', 'Arrived'),
  inVisit('in_visit', 'In Visit'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  const VisitStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isTerminal => this == completed || this == cancelled;

  VisitStatus? get nextStatus => switch (this) {
        VisitStatus.assigned => VisitStatus.enRoute,
        VisitStatus.enRoute => VisitStatus.arrived,
        VisitStatus.arrived => VisitStatus.inVisit,
        VisitStatus.inVisit => VisitStatus.completed,
        VisitStatus.completed || VisitStatus.cancelled => null,
      };

  String? get nextActionLabel => switch (this) {
        VisitStatus.assigned => 'Mark En Route',
        VisitStatus.enRoute => 'Mark Arrived',
        VisitStatus.arrived => 'Start Visit',
        VisitStatus.inVisit => 'Complete Visit',
        VisitStatus.completed || VisitStatus.cancelled => null,
      };

  static VisitStatus fromDb(String value) => VisitStatus.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => VisitStatus.assigned,
      );
}

enum LocationSource {
  ping('ping', 'Manager Ping'),
  periodic('periodic', 'Periodic Shift Update'),
  checkIn('check_in', 'HQ Check-In'),
  visitEvent('visit_event', 'Visit Stamp');

  const LocationSource(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static LocationSource fromDb(String value) => LocationSource.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => LocationSource.periodic,
      );
}

enum PingStatus {
  sent('sent', 'Waiting for phone…'),
  answered('answered', 'Answered'),
  noResponse('no_response', 'No response'),
  locationOff('location_off', 'Location off'),
  permissionDenied('permission_denied', 'Permission denied'),
  gpsTimeout('gps_timeout', 'GPS timeout'),
  outsideShift('outside_shift', 'Outside shift');

  const PingStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isFailure =>
      this != sent && this != answered;

  static PingStatus fromDb(String value) => PingStatus.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => PingStatus.noResponse,
      );
}

enum GeofenceEventType {
  enter('enter', 'Entered HQ'),
  exit('exit', 'Exited HQ');

  const GeofenceEventType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static GeofenceEventType fromDb(String value) =>
      GeofenceEventType.values.firstWhere(
        (e) => e.dbValue == value,
        orElse: () => GeofenceEventType.enter,
      );
}
