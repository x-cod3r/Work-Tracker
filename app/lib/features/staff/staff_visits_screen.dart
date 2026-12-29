import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/offline_queue_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

class StaffVisitsScreen extends ConsumerStatefulWidget {
  const StaffVisitsScreen({super.key});

  @override
  ConsumerState<StaffVisitsScreen> createState() => _StaffVisitsScreenState();
}

class _StaffVisitsScreenState extends ConsumerState<StaffVisitsScreen> {
  final Set<String> _updatingIds = {};

  Future<void> _transition(
    Visit visit,
    VisitStatus nextStatus, {
    String? cancelReason,
  }) async {
    setState(() => _updatingIds.add(visit.id));
    final now = DateTime.now();
    try {
      final repo = ref.read(repositoryProvider);
      final battery = repo.isDemoMode
          ? 78
          : await ref.read(deviceServiceProvider).getBatteryLevel();
      double? lat;
      double? lng;
      double? acc;
      bool isMock = false;

      if (repo.isDemoMode) {
        lat = 30.0444;
        lng = 31.2119;
        acc = 18;
      } else {
        final fix = await ref.read(locationServiceProvider).acquireBalancedFix();
        if (fix.isSuccess) {
          lat = fix.lat;
          lng = fix.lng;
          acc = fix.accuracyM;
          isMock = fix.isMock;
        }
      }

      try {
        await repo.updateVisitStatus(
          visitId: visit.id,
          status: nextStatus,
          cancelReason: cancelReason,
          lat: lat,
          lng: lng,
          accuracyM: acc,
          batteryPct: battery,
          isMock: isMock,
          recordedAt: now,
        );
      } catch (_) {
        // Offline queue fallback preserving original timestamp
        await ref.read(offlineQueueProvider).enqueue(
          type: QueuedActionType.visitStatus,
          recordedAt: now,
          payload: {
            'visit_id': visit.id,
            'status': nextStatus.dbValue,
            'cancel_reason': cancelReason,
            'lat': lat,
            'lng': lng,
            'accuracy_m': acc,
            'battery_pct': battery,
            'is_mock': isMock,
          },
        );
      }

      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${visit.patientRef} updated to ${nextStatus.label}.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingIds.remove(visit.id));
    }
  }

  Future<void> _promptCancel(Visit visit) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${visit.patientRef}'),
        content: TextField(
          key: const Key('visit_cancel_reason_field'),
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Cancellation reason (required)',
            hintText: 'e.g. Family rescheduled to tomorrow',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Back'),
          ),
          FilledButton(
            key: const Key('visit_cancel_confirm_btn'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.dangerRed),
            onPressed: () {
              if (reasonCtrl.text.trim().length < 3) return;
              Navigator.pop(ctx, reasonCtrl.text.trim());
            },
            child: const Text('Confirm Cancel'),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
    if (reason != null && reason.isNotEmpty) {
      await _transition(visit, VisitStatus.cancelled, cancelReason: reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visitsAsync = ref.watch(visitsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('My Home Visits')),
      body: visitsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (visits) {
          if (visits.isEmpty) {
            return const Center(child: Text('No visits assigned today.'));
          }
          return RefreshIndicator(
            onRefresh: () async =>
                ref.read(dataRefreshProvider.notifier).bump(),
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: visits.length,
              itemBuilder: (context, i) {
                final v = visits[i];
                final busy = _updatingIds.contains(v.id);
                final next = v.status.nextStatus;
                final nextLabel = v.status.nextActionLabel;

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
                                '${v.patientRef} • ${v.area}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            StatusBadge(
                              label: v.status.label,
                              color: StatusBadge.forVisitStatus(v.status),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Scheduled: ${TimeUtils.formatHm(v.scheduledStart)} – ${TimeUtils.formatHm(v.scheduledEnd)}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF475569),
                          ),
                        ),
                        if (v.addressNote != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Note: ${v.addressNote}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                        if (v.cancelReason != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Cancelled: ${v.cancelReason}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.dangerRed,
                            ),
                          ),
                        ],
                        if (!v.status.isTerminal) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              if (next != null && nextLabel != null)
                                Expanded(
                                  child: FilledButton(
                                    key: Key('visit_next_btn_${v.id}'),
                                    onPressed: busy
                                        ? null
                                        : () => _transition(v, next),
                                    child: Text(nextLabel),
                                  ),
                                ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                key: Key('visit_cancel_btn_${v.id}'),
                                onPressed:
                                    busy ? null : () => _promptCancel(v),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
