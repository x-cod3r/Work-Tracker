import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/models.dart';
import 'time_utils.dart';

/// Generates RFC 4180 attendance CSV files for external payroll processing.
class CsvExporter {
  const CsvExporter._();

  static const List<String> headers = [
    'Date',
    'Employee',
    'Email',
    'Planned Start',
    'Planned End',
    'Status',
    'Check-In',
    'Check-In Method',
    'Left HQ',
    'Check-Out',
    'Check-Out Method',
    'Late Minutes',
    'Worked Hours',
    'Override Reason',
  ];

  static String escapeField(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static String buildAttendanceCsv({
    required List<Shift> shifts,
    required Map<String, UserProfile> profilesById,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(headers.map(escapeField).join(','));

    for (final shift in shifts) {
      final staff = profilesById[shift.staffId];
      final worked = TimeUtils.workedHours(shift.checkInAt, shift.checkOutAt);
      final row = [
        TimeUtils.formatDate(shift.shiftDate),
        staff?.name ?? shift.staffId,
        staff?.email ?? '',
        TimeUtils.formatHm(shift.plannedStart),
        TimeUtils.formatHm(shift.plannedEnd),
        shift.status.label,
        TimeUtils.formatHm(shift.checkInAt),
        shift.checkInMethod?.label ?? '',
        TimeUtils.formatHm(shift.leftHqAt),
        TimeUtils.formatHm(shift.checkOutAt),
        shift.checkOutMethod?.label ?? '',
        shift.lateMinutes.toString(),
        worked.toStringAsFixed(2),
        shift.overrideReason ?? '',
      ];
      buffer.writeln(row.map(escapeField).join(','));
    }
    return buffer.toString();
  }

  static Future<File> writeCsvToTempFile(String csv, String filename) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    return file.writeAsString(csv);
  }

  static Future<void> shareCsv(String csv, String filename) async {
    final file = await writeCsvToTempFile(csv, filename);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Work Tracker Attendance Export ($filename)',
      ),
    );
  }
}
