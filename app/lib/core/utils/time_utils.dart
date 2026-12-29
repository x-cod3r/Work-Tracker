import 'package:intl/intl.dart';

class TimeUtils {
  const TimeUtils._();

  static final DateFormat _hmFormat = DateFormat('HH:mm');
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _shortDateTime = DateFormat('MMM d, HH:mm');

  static String formatHm(DateTime? dt) =>
      dt == null ? '—' : _hmFormat.format(dt.toLocal());

  static String formatDate(DateTime dt) => _dateFormat.format(dt.toLocal());

  static String formatShortDateTime(DateTime? dt) =>
      dt == null ? '—' : _shortDateTime.format(dt.toLocal());

  /// Formats a human-readable relative age ("just now", "4m ago", "2h ago").
  static String relativeAge(DateTime? dt, {DateTime? now}) {
    if (dt == null) return 'No location yet';
    final ref = now ?? DateTime.now();
    final diff = ref.difference(dt);
    if (diff.inSeconds < 45) return 'Updated just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  /// Computes worked hours between check-in and check-out (rounded to 2 decimals).
  static double workedHours(DateTime? checkIn, DateTime? checkOut) {
    if (checkIn == null || checkOut == null) return 0;
    final minutes = checkOut.difference(checkIn).inMinutes;
    if (minutes <= 0) return 0;
    return double.parse((minutes / 60.0).toStringAsFixed(2));
  }

  /// Checks whether [timestamp] falls inside a shift's geofence acceptance window.
  static bool isWithinShiftWindow({
    required DateTime timestamp,
    required DateTime plannedStart,
    required DateTime plannedEnd,
    int beforeMinutes = 60,
    int afterMinutes = 60,
  }) {
    final start = plannedStart.subtract(Duration(minutes: beforeMinutes));
    final end = plannedEnd.add(Duration(minutes: afterMinutes));
    return !timestamp.isBefore(start) && !timestamp.isAfter(end);
  }
}
