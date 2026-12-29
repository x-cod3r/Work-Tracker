import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

/// Android device setup & OEM battery killer checklist (§5.1 & §10).
/// Includes Play Store prominent disclosure before requesting background location.
class OemSetupScreen extends ConsumerStatefulWidget {
  const OemSetupScreen({super.key});

  @override
  ConsumerState<OemSetupScreen> createState() => _OemSetupScreenState();
}

class _OemSetupScreenState extends ConsumerState<OemSetupScreen> {
  DeviceHealth _health = const DeviceHealth();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final health = await ref.read(deviceServiceProvider).inspectDeviceHealth();
    try {
      await ref.read(repositoryProvider).updateDeviceHealth(health);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _health = health;
      _loading = false;
    });
  }

  Future<void> _requestBackgroundLocationWithDisclosure() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Background Location Disclosure'),
        content: const Text(
          'Work Tracker collects location data in the background to enable automatic 500 m HQ geofence check-in/out and on-demand manager Pings ONLY during your scheduled shifts, even when the app is closed or not in use. No location is collected outside shift hours.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not Now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue to Permission'),
          ),
        ],
      ),
    );
    if (proceed != true) return;

    await Geolocator.requestPermission();
    await Permission.locationAlways.request();
    await _refresh();
  }

  Future<void> _requestNotifications() async {
    await Permission.notification.request();
    await _refresh();
  }

  Future<void> _requestBatteryExemption() async {
    await Permission.ignoreBatteryOptimizations.request();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phone Reliability Checklist'),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'Re-check device status',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Complete these steps so HQ geofence check-in and on-shift Pings stay reliable without draining battery.',
                  style: TextStyle(color: Color(0xFF475569)),
                ),
                const SizedBox(height: 12),
                _CheckTile(
                  title: 'Location Services (GPS) Enabled',
                  subtitle: _health.locationServiceEnabled
                      ? 'GPS is turned on.'
                      : 'Turn on device Location so check-in and Pings work.',
                  ok: _health.locationServiceEnabled,
                  actionLabel: 'Open Settings',
                  onAction: () async {
                    await Geolocator.openLocationSettings();
                    await _refresh();
                  },
                ),
                _CheckTile(
                  title: 'Location Permission ("Allow all the time")',
                  subtitle: _health.backgroundLocationGranted
                      ? 'Background location granted for automatic HQ check-in.'
                      : 'Required for automatic 500 m HQ check-in without opening the app.',
                  ok: _health.backgroundLocationGranted,
                  actionLabel: 'Grant',
                  onAction: _requestBackgroundLocationWithDisclosure,
                ),
                _CheckTile(
                  title: 'Notifications Enabled',
                  subtitle: _health.notificationsGranted
                      ? 'Shift reminders and active-shift status indicator enabled.'
                      : 'Required for Android foreground shift status & visit alerts.',
                  ok: _health.notificationsGranted,
                  actionLabel: 'Allow',
                  onAction: _requestNotifications,
                ),
                _CheckTile(
                  title: 'Battery Optimization Exemption',
                  subtitle: _health.batteryOptimizationIgnored
                      ? 'Work Tracker is exempt from aggressive background killing.'
                      : 'Prevents Android OEMs from killing Ping wake-ups during shifts.',
                  ok: _health.batteryOptimizationIgnored,
                  actionLabel: 'Exempt',
                  onAction: _requestBatteryExemption,
                ),
                const SizedBox(height: 16),
                const Text(
                  'OEM-Specific Setup Tips (Egypt Common Devices)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const _OemGuideCard(
                  brand: 'Xiaomi / Redmi / POCO (MIUI & HyperOS)',
                  steps:
                      '1. Settings → Apps → Work Tracker → Autostart: ON.\n'
                      '2. Battery saver → select "No restrictions".\n'
                      '3. Lock Work Tracker in Recents view during shifts.',
                ),
                const _OemGuideCard(
                  brand: 'Honor / Huawei (MagicOS / EMUI)',
                  steps:
                      '1. Settings → Battery → App launch → Work Tracker.\n'
                      '2. Disable "Manage automatically" and enable Auto-launch, Secondary launch, and Run in background.',
                ),
                const _OemGuideCard(
                  brand: 'Samsung (One UI)',
                  steps:
                      '1. Settings → Apps → Work Tracker → Battery → select "Unrestricted".\n'
                      '2. Device Care → Battery → Background usage limits → add Work Tracker to "Never sleeping apps".',
                ),
                const _OemGuideCard(
                  brand: 'OPPO / Realme / Vivo',
                  steps:
                      '1. App Info → Battery usage → enable "Allow foreground activity" & "Allow background activity".\n'
                      '2. Enable "Allow auto launch".',
                ),
              ],
            ),
    );
  }
}

class _CheckTile extends StatelessWidget {
  const _CheckTile({
    required this.title,
    required this.subtitle,
    required this.ok,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final bool ok;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              (ok ? AppTheme.successGreen : AppTheme.accentAmber)
                  .withValues(alpha: 0.14),
          child: Icon(
            ok ? Icons.check_circle : Icons.warning_amber_rounded,
            color: ok ? AppTheme.successGreen : AppTheme.accentAmber,
          ),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: ok
            ? const Text(
                'OK',
                style: TextStyle(
                  color: AppTheme.successGreen,
                  fontWeight: FontWeight.w700,
                ),
              )
            : TextButton(
                onPressed: onAction,
                child: Text(actionLabel),
              ),
      ),
    );
  }
}

class _OemGuideCard extends StatelessWidget {
  const _OemGuideCard({required this.brand, required this.steps});

  final String brand;
  final String steps;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: Text(brand, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedAlignment: Alignment.centerLeft,
        children: [
          Text(steps, style: const TextStyle(fontSize: 13, height: 1.45)),
        ],
      ),
    );
  }
}
