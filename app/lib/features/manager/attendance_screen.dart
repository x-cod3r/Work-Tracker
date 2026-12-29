import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_exporter.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key});

  Future<void> _exportCsv(
    BuildContext context,
    WidgetRef ref,
    List<Shift> shifts,
    Map<String, UserProfile> profilesById,
  ) async {
    final csv = CsvExporter.buildAttendanceCsv(
      shifts: shifts,
      profilesById: profilesById,
    );
    final now = DateTime.now();
    final filename = 'attendance_${TimeUtils.formatDate(now)}.csv';

    await ref.read(repositoryProvider).logAttendanceExport(
          from: shifts.isEmpty ? now : shifts.last.shiftDate,
          to: shifts.isEmpty ? now : shifts.first.shiftDate,
          rowCount: shifts.length,
        );
    ref.read(dataRefreshProvider.notifier).bump();

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Attendance CSV Ready'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${shifts.length} row(s) exported & recorded in Audit Log.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    csv,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: csv));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('CSV copied to clipboard.')),
              );
            },
            child: const Text('Copy CSV'),
          ),
          FilledButton.icon(
            onPressed: () async {
              try {
                await CsvExporter.shareCsv(csv, filename);
              } catch (_) {
                await Clipboard.setData(ClipboardData(text: csv));
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            icon: const Icon(Icons.share),
            label: const Text('Share File'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shiftsAsync = ref.watch(shiftsProvider);
    final staffList = ref.watch(teamStaffProvider).value ?? const [];
    final staffById = {for (final s in staffList) s.id: s};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance Sheet'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonalIcon(
              key: const Key('export_csv_button'),
              onPressed: shiftsAsync.hasValue
                  ? () => _exportCsv(
                        context,
                        ref,
                        shiftsAsync.value!,
                        staffById,
                      )
                  : null,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Export CSV'),
            ),
          ),
        ],
      ),
      body: shiftsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (shifts) {
          if (shifts.isEmpty) {
            return const Center(child: Text('No attendance records found.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: shifts.length,
            itemBuilder: (context, i) {
              final sh = shifts[i];
              final staff = staffById[sh.staffId];
              final worked = TimeUtils.workedHours(sh.checkInAt, sh.checkOutAt);

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              staff?.name ?? sh.staffId,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          StatusBadge(
                            label: sh.status.label,
                            color: StatusBadge.forShiftStatus(sh.status),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${TimeUtils.formatDate(sh.shiftDate)} • Planned ${TimeUtils.formatHm(sh.plannedStart)}–${TimeUtils.formatHm(sh.plannedEnd)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text(
                            'In: ${TimeUtils.formatHm(sh.checkInAt)} (${sh.checkInMethod?.label ?? '—'})',
                            style: const TextStyle(fontSize: 13),
                          ),
                          Text(
                            'Out: ${TimeUtils.formatHm(sh.checkOutAt)}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          Text(
                            'Hours: ${worked.toStringAsFixed(2)}h',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (sh.lateMinutes > 0)
                            Text(
                              'Late: ${sh.lateMinutes}m',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppTheme.accentAmber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      if (sh.overrideReason != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Override: ${sh.overrideReason}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.infoBlue,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
