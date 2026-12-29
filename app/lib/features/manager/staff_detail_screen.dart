import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

class StaffDetailScreen extends ConsumerStatefulWidget {
  const StaffDetailScreen({super.key, required this.staffId});

  final String staffId;

  @override
  ConsumerState<StaffDetailScreen> createState() => _StaffDetailScreenState();
}

class _StaffDetailScreenState extends ConsumerState<StaffDetailScreen> {
  bool _pinging = false;

  Future<void> _ping(UserProfile staff) async {
    setState(() => _pinging = true);
    try {
      final res = await ref.read(repositoryProvider).pingStaff(staff.id);
      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.status == PingStatus.answered
                ? 'Fresh location received from ${staff.name}.'
                : 'Ping failed: ${res.status.label}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Bad state: ', '')),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  Future<void> _showOverrideDialog(Shift shift) async {
    var selectedStatus = shift.status;
    final reasonCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Manual Shift Override'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<ShiftStatus>(
                initialValue: selectedStatus,
                decoration: const InputDecoration(labelText: 'New Shift Status'),
                items: ShiftStatus.values
                    .map(
                      (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedStatus = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('override_reason_field'),
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Required audit reason',
                  hintText: 'e.g. Phone battery died at HQ arrival',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('override_save_button'),
              onPressed: () async {
                if (reasonCtrl.text.trim().length < 3) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please enter an audit reason (3+ chars).'),
                    ),
                  );
                  return;
                }
                await ref.read(repositoryProvider).overrideShift(
                      shiftId: shift.id,
                      status: selectedStatus,
                      reason: reasonCtrl.text.trim(),
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Apply Override'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    if (saved == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffList = ref.watch(teamStaffProvider).value ?? const [];
    final staff = staffList.where((s) => s.id == widget.staffId).firstOrNull;
    final shifts = (ref.watch(shiftsProvider).value ?? const [])
        .where((s) => s.staffId == widget.staffId)
        .toList();
    final todayShift = shifts.firstOrNull;
    final visits = (ref.watch(visitsProvider).value ?? const [])
        .where((v) => v.staffId == widget.staffId)
        .toList();

    if (staff == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Staff Detail')),
        body: const Center(child: Text('Staff member not found.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(staff.name),
        actions: [
          if (todayShift != null)
            TextButton.icon(
              key: const Key('staff_detail_override_btn'),
              onPressed: () => _showOverrideDialog(todayShift),
              icon: const Icon(Icons.edit_note),
              label: const Text('Override'),
            ),
        ],
      ),
      body: FutureBuilder<List<LocationPoint>>(
        future: ref
            .watch(repositoryProvider)
            .getLocationHistory(staffId: staff.id, limit: 30),
        builder: (context, snapshot) {
          final points = snapshot.data ?? const <LocationPoint>[];

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Overview & Ping action
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  staff.email,
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 13,
                                  ),
                                ),
                                if (staff.phone != null)
                                  Text(
                                    staff.phone!,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                              ],
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: (_pinging ||
                                    todayShift?.isActive != true ||
                                    !staff.hasConsented)
                                ? null
                                : () => _ping(staff),
                            icon: const Icon(Icons.my_location),
                            label: const Text('Ping Now'),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (todayShift != null)
                            StatusBadge(
                              label: todayShift.status.label,
                              color:
                                  StatusBadge.forShiftStatus(todayShift.status),
                            ),
                          if (staff.lastBatteryPct != null)
                            StatusBadge(
                              label: 'Battery ${staff.lastBatteryPct}%',
                              color: staff.isLowBattery
                                  ? AppTheme.dangerRed
                                  : AppTheme.infoBlue,
                              icon: Icons.battery_std,
                            ),
                          if (staff.lastIsMock)
                            const StatusBadge(
                              label: 'Mock GPS Flagged',
                              color: AppTheme.dangerRed,
                              icon: Icons.gpp_maybe,
                            ),
                          if (staff.lastImpossibleTravel)
                            const StatusBadge(
                              label: 'Impossible Travel',
                              color: AppTheme.dangerRed,
                              icon: Icons.speed,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        staff.hasLocation
                            ? 'Last fix: ${staff.lastLat!.toStringAsFixed(5)}, ${staff.lastLng!.toStringAsFixed(5)} (±${staff.lastAccuracyM?.round() ?? 0} m) • ${TimeUtils.relativeAge(staff.lastLocationAt)}'
                            : 'No location received yet.',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),

              // Today's Shift Summary
              if (todayShift != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Today’s Shift Timeline',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _RowMeta(
                          'Planned Window',
                          '${TimeUtils.formatHm(todayShift.plannedStart)} – ${TimeUtils.formatHm(todayShift.plannedEnd)}',
                        ),
                        _RowMeta(
                          'HQ Check-In',
                          todayShift.checkInAt != null
                              ? '${TimeUtils.formatHm(todayShift.checkInAt)} (${todayShift.checkInMethod?.label ?? ''})'
                              : 'Not checked in',
                        ),
                        _RowMeta(
                          'Left HQ',
                          TimeUtils.formatHm(todayShift.leftHqAt),
                        ),
                        _RowMeta(
                          'Check-Out',
                          todayShift.checkOutAt != null
                              ? '${TimeUtils.formatHm(todayShift.checkOutAt)} (${todayShift.checkOutMethod?.label ?? ''})'
                              : 'Active / pending',
                        ),
                        if (todayShift.overrideReason != null)
                          _RowMeta('Override Reason', todayShift.overrideReason!),
                      ],
                    ),
                  ),
                ),
              ],

              // Device Health
              const SizedBox(height: 12),
              const Text(
                'Device Health',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      _HealthRow(
                        'Location Services',
                        staff.deviceHealth.locationServiceEnabled,
                      ),
                      _HealthRow(
                        'Location Permission',
                        staff.deviceHealth.locationPermissionGranted,
                      ),
                      _HealthRow(
                        'Background Location ("Always")',
                        staff.deviceHealth.backgroundLocationGranted,
                      ),
                      _HealthRow(
                        'Battery Optimization Exempt',
                        staff.deviceHealth.batteryOptimizationIgnored,
                      ),
                    ],
                  ),
                ),
              ),

              // Assigned Visits
              const SizedBox(height: 12),
              const Text(
                'Assigned Home Visits',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              if (visits.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('No visits assigned.'),
                  ),
                )
              else
                for (final v in visits)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${v.patientRef} • ${v.area}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${TimeUtils.formatHm(v.scheduledStart)}–${TimeUtils.formatHm(v.scheduledEnd)}',
                      ),
                      trailing: StatusBadge(
                        label: v.status.label,
                        color: StatusBadge.forVisitStatus(v.status),
                      ),
                    ),
                  ),

              // Location History Points
              const SizedBox(height: 12),
              const Text(
                'Recent On-Shift Location Points',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              if (points.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('No location points recorded for this shift.'),
                  ),
                )
              else
                for (final pt in points)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        pt.isMock || pt.impossibleTravel
                            ? Icons.gpp_maybe
                            : Icons.gps_fixed,
                        color: pt.isMock || pt.impossibleTravel
                            ? AppTheme.dangerRed
                            : AppTheme.primaryTeal,
                      ),
                      title: Text(
                        '${pt.source.label} • ±${pt.accuracyM.round()} m',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${TimeUtils.formatShortDateTime(pt.recordedAt)} • ${pt.lat.toStringAsFixed(4)}, ${pt.lng.toStringAsFixed(4)}'
                        '${pt.batteryPct != null ? ' • ${pt.batteryPct}%' : ''}'
                        '${pt.isMock ? ' • MOCK' : ''}'
                        '${pt.impossibleTravel ? ' • IMPOSSIBLE SPEED' : ''}',
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _RowMeta extends StatelessWidget {
  const _RowMeta(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow(this.label, this.ok);

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.warning_amber_rounded,
            size: 18,
            color: ok ? AppTheme.successGreen : AppTheme.accentAmber,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Text(
            ok ? 'OK' : 'Needs Setup',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: ok ? AppTheme.successGreen : AppTheme.accentAmber,
            ),
          ),
        ],
      ),
    );
  }
}
