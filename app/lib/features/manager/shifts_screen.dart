import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';
import 'staff_detail_screen.dart';

class ShiftsScreen extends ConsumerWidget {
  const ShiftsScreen({super.key});

  Future<void> _showCreateShiftDialog(
    BuildContext context,
    WidgetRef ref,
    List<UserProfile> staffList,
    List<ShiftTemplate> templates,
  ) async {
    if (staffList.isEmpty) return;
    var selectedStaffId = staffList.first.id;
    var selectedTemplate = templates.firstOrNull;
    var shiftDate = DateTime.now();
    var periodicEnabled = false;
    var periodicInterval = 15;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Assign Shift'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedStaffId,
                  decoration: const InputDecoration(labelText: 'Staff Member'),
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
                const SizedBox(height: 12),
                if (templates.isNotEmpty)
                  DropdownButtonFormField<ShiftTemplate>(
                    initialValue: selectedTemplate,
                    decoration:
                        const InputDecoration(labelText: 'Shift Template'),
                    items: templates
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(
                              '${t.name} (${t.startTime}–${t.endTime})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => selectedTemplate = v),
                  ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Shift Date'),
                  subtitle: Text(TimeUtils.formatDate(shiftDate)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: shiftDate,
                      firstDate:
                          DateTime.now().subtract(const Duration(days: 7)),
                      lastDate: DateTime.now().add(const Duration(days: 60)),
                    );
                    if (picked != null) setState(() => shiftDate = picked);
                  },
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable periodic shift points'),
                  subtitle: const Text('Off by default to save battery'),
                  value: periodicEnabled,
                  onChanged: (v) => setState(() => periodicEnabled = v),
                ),
                if (periodicEnabled)
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 15, label: Text('15 min')),
                      ButtonSegment(value: 30, label: Text('30 min')),
                    ],
                    selected: {periodicInterval},
                    onSelectionChanged: (s) =>
                        setState(() => periodicInterval = s.first),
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
                final startParts =
                    (selectedTemplate?.startTime ?? '08:00').split(':');
                final endParts =
                    (selectedTemplate?.endTime ?? '16:00').split(':');
                final start = DateTime(
                  shiftDate.year,
                  shiftDate.month,
                  shiftDate.day,
                  int.parse(startParts[0]),
                  int.parse(startParts[1]),
                );
                var end = DateTime(
                  shiftDate.year,
                  shiftDate.month,
                  shiftDate.day,
                  int.parse(endParts[0]),
                  int.parse(endParts[1]),
                );
                if (!end.isAfter(start)) {
                  end = end.add(const Duration(days: 1));
                }
                await ref.read(repositoryProvider).createShift(
                      staffId: selectedStaffId,
                      templateId: selectedTemplate?.id,
                      shiftDate: shiftDate,
                      plannedStart: start,
                      plannedEnd: end,
                      periodicTrackingEnabled: periodicEnabled,
                      periodicIntervalMin:
                          periodicEnabled ? periodicInterval : null,
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Create Shift'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  Future<void> _showCreateTemplateDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameCtrl = TextEditingController();
    final startCtrl = TextEditingController(text: '09:00');
    final endCtrl = TextEditingController(text: '17:00');

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Shift Template'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Template Name',
                hintText: 'e.g. Midday Shift',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: startCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Start (HH:mm)',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: endCtrl,
                    decoration: const InputDecoration(
                      labelText: 'End (HH:mm)',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await ref.read(repositoryProvider).createShiftTemplate(
                    name: nameCtrl.text.trim(),
                    startTime: startCtrl.text.trim(),
                    endTime: endCtrl.text.trim(),
                  );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save Template'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    if (created == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shiftsAsync = ref.watch(shiftsProvider);
    final staffList = ref.watch(teamStaffProvider).value ?? const [];
    final templates = ref.watch(shiftTemplatesProvider).value ?? const [];
    final staffById = {for (final s in staffList) s.id: s};

    return Scaffold(
      appBar: AppBar(title: const Text('Shifts & Roster')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            _showCreateShiftDialog(context, ref, staffList, templates),
        icon: const Icon(Icons.add),
        label: const Text('Assign Shift'),
      ),
      body: shiftsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (shifts) => RefreshIndicator(
          onRefresh: () async => ref.read(dataRefreshProvider.notifier).bump(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Shift Templates',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  TextButton.icon(
                    key: const Key('shifts_add_template_btn'),
                    onPressed: () => _showCreateTemplateDialog(context, ref),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('New Template'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (templates.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final t in templates)
                      Chip(
                        avatar: const Icon(Icons.schedule, size: 16),
                        label: Text('${t.name} ${t.startTime}–${t.endTime}'),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              const Text(
                'Scheduled & Active Shifts',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              for (final sh in shifts)
                Card(
                  child: ListTile(
                    title: Text(
                      staffById[sh.staffId]?.name ?? sh.staffId,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${TimeUtils.formatDate(sh.shiftDate)} • ${TimeUtils.formatHm(sh.plannedStart)}–${TimeUtils.formatHm(sh.plannedEnd)}',
                        ),
                        if (sh.checkInAt != null)
                          Text(
                            'In: ${TimeUtils.formatHm(sh.checkInAt)} (${sh.checkInMethod?.label ?? ''})'
                            '${sh.leftHqAt != null ? ' • Left HQ: ${TimeUtils.formatHm(sh.leftHqAt)}' : ''}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        if (sh.periodicTrackingEnabled == true)
                          Text(
                            'Periodic tracking: every ${sh.periodicIntervalMin ?? 15} min',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                      ],
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        StatusBadge(
                          label: sh.status.label,
                          color: StatusBadge.forShiftStatus(sh.status),
                        ),
                        if (sh.isLate) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Late ${sh.lateMinutes}m',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.accentAmber,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => StaffDetailScreen(staffId: sh.staffId),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
