import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../providers/app_providers.dart';

/// Full transparency screen for staff (§3, §8, §13): shows every single
/// location point and manager Ping ever shared from the employee's device.
class ShareHistoryScreen extends ConsumerWidget {
  const ShareHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(staffShareHistoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Location Share History')),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (points) => RefreshIndicator(
          onRefresh: () async => ref.read(dataRefreshProvider.notifier).bump(),
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.primaryTeal.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.primaryTeal.withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.visibility_outlined, color: AppTheme.primaryTeal),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Complete transparency log: every Ping, HQ check-in, visit stamp, and periodic shift point sent from your phone appears here. Nothing is collected outside shift hours.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (points.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No locations have been shared yet.'),
                  ),
                )
              else
                for (final pt in points)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor:
                            AppTheme.primaryTeal.withValues(alpha: 0.14),
                        child: const Icon(
                          Icons.location_on_outlined,
                          color: AppTheme.primaryTeal,
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              pt.source.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          StatusBadge(
                            label: '±${pt.accuracyM.round()} m',
                            color: AppTheme.infoBlue,
                          ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(
                            '${TimeUtils.formatShortDateTime(pt.recordedAt)} • '
                            '${pt.lat.toStringAsFixed(4)}, ${pt.lng.toStringAsFixed(4)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (pt.batteryPct != null)
                            Text(
                              'Battery at share: ${pt.batteryPct}%'
                              '${pt.requestedBy != null ? ' • Shared with Senior Manager' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                        ],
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
