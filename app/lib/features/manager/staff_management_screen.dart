import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_badge.dart';
import '../../providers/app_providers.dart';

class StaffManagementScreen extends ConsumerWidget {
  const StaffManagementScreen({super.key});

  Future<void> _showCreateStaffDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Staff Account'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Work Email'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number (optional)',
                  hintText: '+20 100 ...',
                ),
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
              if (nameCtrl.text.trim().isEmpty ||
                  !emailCtrl.text.contains('@')) {
                return;
              }
              try {
                final result =
                    await ref.read(repositoryProvider).createStaffAccount(
                          name: nameCtrl.text.trim(),
                          email: emailCtrl.text.trim(),
                          phone: phoneCtrl.text.trim(),
                        );
                if (!ctx.mounted) return;
                Navigator.pop(ctx, true);
                await showDialog<void>(
                  context: context,
                  builder: (infoCtx) => AlertDialog(
                    title: const Text('Account Created'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Share these one-time credentials securely with the employee:',
                        ),
                        const SizedBox(height: 10),
                        SelectableText('Email: ${result.email}'),
                        SelectableText(
                          'Temp Password: ${result.temporaryPassword}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text:
                                  'Work Tracker Login\nEmail: ${result.email}\nTemporary Password: ${result.temporaryPassword}',
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Credentials copied.'),
                            ),
                          );
                        },
                        child: const Text('Copy'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(infoCtx),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                );
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(e.toString().replaceFirst('Bad state: ', '')),
                    backgroundColor: AppTheme.dangerRed,
                  ),
                );
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    if (created == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffAsync = ref.watch(teamStaffProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Staff Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateStaffDialog(context, ref),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Staff'),
      ),
      body: staffAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (staffList) => ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
          itemCount: staffList.length,
          itemBuilder: (context, i) {
            final s = staffList[i];
            return Card(
              child: ListTile(
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    StatusBadge(
                      label: s.active ? 'Active' : 'Deactivated',
                      color: s.active
                          ? AppTheme.successGreen
                          : AppTheme.dangerRed,
                    ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s.email}${s.phone != null ? ' • ${s.phone}' : ''}'),
                    const SizedBox(height: 4),
                    Text(
                      'Consent: ${s.hasConsented ? 'Recorded (${s.consentVersion})' : 'Pending'} • '
                      'Device: ${s.deviceId != null ? 'Bound' : 'Unbound'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) async {
                    if (action == 'toggle') {
                      await ref
                          .read(repositoryProvider)
                          .setStaffActive(s.id, !s.active);
                    } else if (action == 'reset_device') {
                      await ref
                          .read(repositoryProvider)
                          .resetStaffDevice(s.id);
                    }
                    ref.read(dataRefreshProvider.notifier).bump();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(s.active ? 'Deactivate Account' : 'Reactivate Account'),
                    ),
                    const PopupMenuItem(
                      value: 'reset_device',
                      child: Text('Reset Device Binding'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
