import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../providers/app_providers.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  IconData _iconForType(String type) => switch (type) {
        'hq_arrival' || 'hq_departure' => Icons.apartment_rounded,
        'late_checkin' => Icons.schedule_rounded,
        'mock_location_detected' || 'impossible_travel' => Icons.gpp_maybe,
        'low_battery_pause' => Icons.battery_alert_rounded,
        'ping_failed' || 'ping_no_response' => Icons.location_off_rounded,
        'new_device_signin' => Icons.devices_other_rounded,
        'visit_assigned' || 'visit_completed' || 'visit_cancelled' =>
          Icons.home_work_outlined,
        _ => Icons.notifications_none_rounded,
      };

  Color _colorForType(String type) => switch (type) {
        'mock_location_detected' ||
        'impossible_travel' ||
        'ping_failed' ||
        'ping_no_response' ||
        'permission_revoked' =>
          AppTheme.dangerRed,
        'late_checkin' || 'low_battery_pause' || 'new_device_signin' =>
          AppTheme.accentAmber,
        'hq_arrival' || 'visit_completed' => AppTheme.successGreen,
        _ => AppTheme.primaryTeal,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          TextButton(
            onPressed: () async {
              await ref
                  .read(repositoryProvider)
                  .markAllNotificationsRead();
              ref.read(dataRefreshProvider.notifier).bump();
            },
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: notificationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('No notifications yet.'),
            );
          }
          return RefreshIndicator(
            onRefresh: () async =>
                ref.read(dataRefreshProvider.notifier).bump(),
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final n = items[i];
                final color = _colorForType(n.type);
                return Card(
                  color: n.isUnread
                      ? AppTheme.primaryTeal.withValues(alpha: 0.04)
                      : Colors.white,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: color.withValues(alpha: 0.14),
                      child: Icon(_iconForType(n.type), color: color, size: 20),
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            n.title,
                            style: TextStyle(
                              fontWeight: n.isUnread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if (n.isUnread)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppTheme.primaryTeal,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 2),
                        Text(n.body, style: const TextStyle(fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(
                          TimeUtils.formatShortDateTime(n.createdAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    onTap: () async {
                      if (n.isUnread) {
                        await ref
                            .read(repositoryProvider)
                            .markNotificationRead(n.id);
                        ref.read(dataRefreshProvider.notifier).bump();
                      }
                    },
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
