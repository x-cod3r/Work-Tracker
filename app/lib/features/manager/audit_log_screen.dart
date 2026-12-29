import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../providers/app_providers.dart';

class AuditLogScreen extends ConsumerWidget {
  const AuditLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(auditLogsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Audit Log')),
      body: logsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (logs) {
          if (logs.isEmpty) {
            return const Center(child: Text('No audit entries recorded yet.'));
          }
          return RefreshIndicator(
            onRefresh: () async =>
                ref.read(dataRefreshProvider.notifier).bump(),
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: logs.length,
              itemBuilder: (context, i) {
                final entry = logs[i];
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE2E8F0),
                      child: Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: AppTheme.primaryDark,
                      ),
                    ),
                    title: Text(
                      entry.action.replaceAll('_', ' ').toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Target: ${entry.targetType} (${entry.targetId ?? '—'})',
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (entry.details.isNotEmpty)
                          Text(
                            entry.details.entries
                                .map((e) => '${e.key}: ${e.value}')
                                .join(' • '),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF475569),
                            ),
                          ),
                        const SizedBox(height: 2),
                        Text(
                          TimeUtils.formatShortDateTime(entry.createdAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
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
