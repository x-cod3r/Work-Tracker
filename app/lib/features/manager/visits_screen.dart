import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

class VisitsScreen extends ConsumerWidget {
  const VisitsScreen({super.key});

  Future<void> _showCreateVisitDialog(
    BuildContext context,
    WidgetRef ref,
    List<UserProfile> staffList,
    bool allowAddressNotes,
  ) async {
    if (staffList.isEmpty) return;
    var selectedStaffId = staffList.first.id;
    var priority = VisitPriority.normal;
    final refCtrl = TextEditingController();
    final areaCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Assign Home Visit'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedStaffId,
                  decoration: const InputDecoration(labelText: 'Assigned Staff'),
                  items: staffList
                      .where((s) => s.active)
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.name),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => selectedStaffId = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Patient Ref Code (no patient name)',
                    hintText: 'e.g. PT-1104',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: areaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Cairo / Giza Area',
                    hintText: 'e.g. Maadi, Cairo or Dokki, Giza',
                  ),
                ),
                if (allowAddressNotes) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Landmark / Address Note (optional)',
                      helperText: 'Operational only — never enter medical data',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<VisitPriority>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: VisitPriority.values
                      .map(
                        (p) => DropdownMenuItem(value: p, child: Text(p.label)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => priority = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (refCtrl.text.trim().isEmpty ||
                    areaCtrl.text.trim().isEmpty) {
                  return;
                }
                final now = DateTime.now();
                await ref.read(repositoryProvider).createVisit(
                      staffId: selectedStaffId,
                      patientRef: refCtrl.text.trim(),
                      area: areaCtrl.text.trim(),
                      addressNote: allowAddressNotes ? noteCtrl.text : null,
                      scheduledStart: now.add(const Duration(minutes: 30)),
                      scheduledEnd: now.add(const Duration(hours: 1, minutes: 30)),
                      priority: priority,
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Assign Visit'),
            ),
          ],
        ),
      ),
    );
    refCtrl.dispose();
    areaCtrl.dispose();
    noteCtrl.dispose();
    if (created == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visitsAsync = ref.watch(visitsProvider);
    final staffList = ref.watch(teamStaffProvider).value ?? const [];
    final team = ref.watch(teamProvider).value;
    final staffById = {for (final s in staffList) s.id: s};

    return Scaffold(
      appBar: AppBar(title: const Text('Home Visits')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateVisitDialog(
          context,
          ref,
          staffList,
          team?.allowVisitAddressNotes ?? true,
        ),
        icon: const Icon(Icons.add_home_work),
        label: const Text('New Visit'),
      ),
      body: visitsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (visits) => RefreshIndicator(
          onRefresh: () async => ref.read(dataRefreshProvider.notifier).bump(),
          child: visits.isEmpty
              ? const Center(child: Text('No visits scheduled.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
                  itemCount: visits.length,
                  itemBuilder: (context, i) {
                    final v = visits[i];
                    final overdue = v.isOverdue();
                    final staffName = staffById[v.staffId]?.name ?? v.staffId;

                    return Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: overdue
                              ? AppTheme.dangerRed
                              : AppTheme.cardBorder,
                          width: overdue ? 1.5 : 1,
                        ),
                      ),
                      child: ExpansionTile(
                        title: Row(
                          children: [
                            Text(
                              v.patientRef,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                v.area,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              '$staffName • ${TimeUtils.formatHm(v.scheduledStart)}–${TimeUtils.formatHm(v.scheduledEnd)}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                StatusBadge(
                                  label: v.status.label,
                                  color: StatusBadge.forVisitStatus(v.status),
                                ),
                                StatusBadge(
                                  label: v.priority.label,
                                  color: StatusBadge.forPriority(v.priority),
                                ),
                                if (overdue)
                                  const StatusBadge(
                                    label: 'OVERDUE',
                                    color: AppTheme.dangerRed,
                                    icon: Icons.warning_amber,
                                  ),
                              ],
                            ),
                          ],
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        expandedAlignment: Alignment.centerLeft,
                        children: [
                          if (v.addressNote != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                'Note: ${v.addressNote}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          if (v.cancelReason != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                'Cancel reason: ${v.cancelReason}',
                                style: const TextStyle(
                                  color: AppTheme.dangerRed,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          const Text(
                            'Status History:',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          if (v.statusHistory.isEmpty)
                            const Text(
                              'No transitions recorded yet.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            )
                          else
                            for (final h in v.statusHistory)
                              Text(
                                '• ${h.status.label} at ${TimeUtils.formatHm(h.at)}'
                                '${h.lat != null ? ' (GPS stamped)' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
