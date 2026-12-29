import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../utils/geo_utils.dart';
import '../utils/time_utils.dart';

class GeofenceDecision {
  const GeofenceDecision({
    required this.shouldUpload,
    this.event,
    this.rejectReason,
    this.distanceMeters,
  });

  final bool shouldUpload;
  final GeofenceEventType? event;
  final String? rejectReason;
  final double? distanceMeters;
}

/// Evaluates HQ geofence transitions on-device before any network call:
/// 1. Strictly discards events outside the shift window (privacy guarantee).
/// 2. Requires fix accuracy <= HQ radius (default 500 m).
/// 3. Applies a 5-minute debounce to suppress GPS flapping at the boundary.
class GeofenceMonitorService {
  GeofenceMonitorService({
    this.debounceDuration = const Duration(minutes: 5),
  });

  final Duration debounceDuration;
  final Map<String, bool> _wasInsideByHq = {};
  final Map<String, DateTime> _lastEventTimeByKey = {};

  GeofenceDecision evaluateFix({
    required HqLocation hq,
    required Shift? shift,
    required Team team,
    required double lat,
    required double lng,
    required double accuracyM,
    required DateTime timestamp,
  }) {
    // Privacy rule (§8): discard outside shift window on-device and never upload.
    if (shift == null ||
        !(shift.status == ShiftStatus.scheduled || shift.isActive)) {
      return const GeofenceDecision(
        shouldUpload: false,
        rejectReason: 'no_eligible_shift',
      );
    }

    final inWindow = TimeUtils.isWithinShiftWindow(
      timestamp: timestamp,
      plannedStart: shift.plannedStart,
      plannedEnd: shift.plannedEnd,
      beforeMinutes: team.checkinWindowBeforeMin,
    );
    if (!inWindow) {
      return const GeofenceDecision(
        shouldUpload: false,
        rejectReason: 'outside_shift_window',
      );
    }

    final dist = GeoUtils.distanceMeters(lat, lng, hq.lat, hq.lng);
    if (accuracyM > hq.radiusM) {
      return GeofenceDecision(
        shouldUpload: false,
        rejectReason: 'accuracy_exceeds_radius',
        distanceMeters: dist,
      );
    }

    final isInside = dist <= hq.radiusM;
    final prevInside = _wasInsideByHq[hq.id];

    GeofenceEventType? transition;
    if (isInside && (prevInside == null || prevInside == false)) {
      transition = GeofenceEventType.enter;
    } else if (!isInside && prevInside == true) {
      transition = GeofenceEventType.exit;
    }

    _wasInsideByHq[hq.id] = isInside;
    if (transition == null) {
      return GeofenceDecision(
        shouldUpload: false,
        rejectReason: 'no_state_change',
        distanceMeters: dist,
      );
    }

    final debounceKey = '${hq.id}:${transition.dbValue}';
    final lastAt = _lastEventTimeByKey[debounceKey];
    if (lastAt != null && timestamp.difference(lastAt) < debounceDuration) {
      return GeofenceDecision(
        shouldUpload: false,
        rejectReason: 'debounced_within_5m',
        distanceMeters: dist,
      );
    }

    _lastEventTimeByKey[debounceKey] = timestamp;
    return GeofenceDecision(
      shouldUpload: true,
      event: transition,
      distanceMeters: dist,
    );
  }

  void reset() {
    _wasInsideByHq.clear();
    _lastEventTimeByKey.clear();
  }
}
