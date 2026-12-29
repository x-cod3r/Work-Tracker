import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/offline_queue_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/time_utils.dart';
import '../../core/widgets/status_badge.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';
import '../onboarding/oem_setup_screen.dart';

class StaffShiftScreen extends ConsumerStatefulWidget {
  const StaffShiftScreen({super.key});

  @override
  ConsumerState<StaffShiftScreen> createState() => _StaffShiftScreenState();
}

class _StaffShiftScreenState extends ConsumerState<StaffShiftScreen> {
  bool _busy = false;

  Future<void> _manualCheckIn(Shift shift, HqLocation hq, Team team) async {
    setState(() => _busy = true);
    try {
      final repo = ref.read(repositoryProvider);
      final battery = await ref.read(deviceServiceProvider).getBatteryLevel();

      double lat;
      double lng;
      double accuracy;
      bool isMock;
      DateTime recordedAt;

      if (repo.isDemoMode) {
        // In Demo Mode, simulate a verified GPS fix inside the 500 m Maadi HQ radius
        lat = hq.lat + 0.0005;
        lng = hq.lng + 0.0004;
        accuracy = 14;
        isMock = false;
        recordedAt = DateTime.now();
      } else {
        final fix = await ref.read(locationServiceProvider).acquireFreshFix();
        if (!fix.isSuccess) {
          throw StateError(fix.errorDetail ?? 'Unable to acquire GPS fix.');
        }
        lat = fix.lat!;
        lng = fix.lng!;
        accuracy = fix.accuracyM ?? 25;
        isMock = fix.isMock;
        recordedAt = fix.recordedAt ?? DateTime.now();
      }

      await repo.manualCheckIn(
        shiftId: shift.id,
        hqId: hq.id,
        lat: lat,
        lng: lng,
        accuracyM: accuracy,
        batteryPct: battery,
        isMock: isMock,
        recordedAt: recordedAt,
      );

      final updatedShift = await repo.getTodayShiftForStaff(shift.staffId);
      if (updatedShift != null && updatedShift.isActive) {
        await ref.read(shiftForegroundServiceProvider).startForShift(
              repo: repo,
              team: team,
              shift: updatedShift,
            );
      }

      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Checked in at ${hq.name}!'),
          backgroundColor: AppTheme.successGreen,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _simulateGeofence(
    GeofenceEventType type,
    Shift shift,
    HqLocation hq,
    Team team,
  ) async {
    setState(() => _busy = true);
    try {
      final repo = ref.read(repositoryProvider);
      final lat = type == GeofenceEventType.enter
          ? hq.lat + 0.0003
          : hq.lat + 0.012;
      final lng = type == GeofenceEventType.enter
          ? hq.lng + 0.0002
          : hq.lng + 0.010;
      final res = await repo.processGeofenceEvent(
        hqId: hq.id,
        event: type,
        lat: lat,
        lng: lng,
        accuracyM: 18,
        batteryPct: 82,
        wifiMatched: type == GeofenceEventType.enter,
      );

      final updated = await repo.getTodayShiftForStaff(shift.staffId);
      if (updated != null && updated.isActive) {
        await ref.read(shiftForegroundServiceProvider).startForShift(
              repo: repo,
              team: team,
              shift: updated,
            );
      } else {
        await ref.read(shiftForegroundServiceProvider).stop();
      }

      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['accepted'] == true
                ? 'HQ Geofence ${type.label}: ${res['action']}'
                : 'Geofence ignored: ${res['reason']}',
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _endShift(Shift shift) async {
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).endShift(shiftId: shift.id);
      await ref.read(shiftForegroundServiceProvider).stop();
      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Shift ended. Location sharing stopped completely.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _flushOfflineQueue() async {
    final repo = ref.read(repositoryProvider);
    final flushed = await ref.read(offlineQueueProvider).flush(repo);
    ref.read(dataRefreshProvider.notifier).bump();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Synced $flushed queued event(s).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authProvider).profile;
    final shiftAsync = ref.watch(staffTodayShiftProvider);
    final teamAsync = ref.watch(teamProvider);
    final hqsAsync = ref.watch(hqLocationsProvider);
    final queueCount = ref.watch(offlineQueueCountProvider).value ?? 0;
    final isDemo = ref.watch(isDemoModeProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Shift'),
        actions: [
          IconButton(
            tooltip: 'Phone Reliability Setup',
            icon: const Icon(Icons.phonelink_setup),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const OemSetupScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authProvider.notifier).signOut(),
          ),
        ],
      ),
      body: shiftAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (shift) {
          final team = teamAsync.value ?? const Team(id: '', name: 'Team');
          final hq = (hqsAsync.value ?? const <HqLocation>[]).firstOrNull;
          final onShift = shift?.isActive == true;

          return RefreshIndicator(
            onRefresh: () async =>
                ref.read(dataRefreshProvider.notifier).bump(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Privacy & Active Shift Banner
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: onShift
                        ? AppTheme.primaryTeal.withValues(alpha: 0.1)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: onShift
                          ? AppTheme.primaryTeal
                          : AppTheme.cardBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        onShift
                            ? Icons.radio_button_checked
                            : Icons.shield_outlined,
                        color: onShift
                            ? AppTheme.primaryTeal
                            : const Color(0xFF475569),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              onShift
                                  ? 'On Shift — Location Sharing Active'
                                  : 'Off Shift — Zero Location Tracking',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: onShift
                                    ? AppTheme.primaryDark
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              onShift
                                  ? 'Responds automatically to manager Pings. Every share is logged in Share Log.'
                                  : 'No GPS points are collected outside your shift window.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Greeting & Shift Details
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                profile?.name ?? 'Field Staff',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (shift != null)
                              StatusBadge(
                                label: shift.status.label,
                                color: StatusBadge.forShiftStatus(shift.status),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (shift == null)
                          const Text('No shift scheduled for today.')
                        else ...[
                          Text(
                            'Today: ${TimeUtils.formatHm(shift.plannedStart)} – ${TimeUtils.formatHm(shift.plannedEnd)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (hq != null)
                            Text(
                              'HQ Geofence: ${hq.name} (${hq.radiusM} m automatic check-in)',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF475569),
                              ),
                            ),
                          if (shift.checkInAt != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Checked in at ${TimeUtils.formatHm(shift.checkInAt)} (${shift.checkInMethod?.label ?? ''})',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.successGreen,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (shift.leftHqAt != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Left HQ at ${TimeUtils.formatHm(shift.leftHqAt)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.infoBlue,
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                          if (shift.status == ShiftStatus.scheduled &&
                              hq != null)
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const Key('staff_manual_checkin_btn'),
                                onPressed: _busy
                                    ? null
                                    : () => _manualCheckIn(shift, hq, team),
                                icon: const Icon(Icons.fingerprint),
                                label: const Text(
                                  'Manual Check-In (Verify Inside 500 m HQ)',
                                ),
                              ),
                            ),
                          if (shift.isActive)
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                key: const Key('staff_end_shift_btn'),
                                onPressed:
                                    _busy ? null : () => _endShift(shift),
                                icon: const Icon(Icons.stop_circle_outlined),
                                label: const Text('End Shift & Stop Sharing'),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Demo-only HQ Geofence Simulator (handy for pilot walkthroughs)
                if (isDemo && shift != null && hq != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    color: const Color(0xFFFFFBEB),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Demo Geofence Simulator (500 m Maadi HQ)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppTheme.accentAmber,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _simulateGeofence(
                                            GeofenceEventType.enter,
                                            shift,
                                            hq,
                                            team,
                                          ),
                                  child: const Text('Enter HQ'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _simulateGeofence(
                                            GeofenceEventType.exit,
                                            shift,
                                            hq,
                                            team,
                                          ),
                                  child: const Text('Exit HQ'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // Offline queue status
                if (queueCount > 0) ...[
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.cloud_upload_outlined,
                        color: AppTheme.accentAmber,
                      ),
                      title: Text('$queueCount offline item(s) queued'),
                      subtitle: const Text(
                        'Original timestamps preserved; will auto-sync online.',
                      ),
                      trailing: TextButton(
                        onPressed: _flushOfflineQueue,
                        child: const Text('Sync Now'),
                      ),
                    ),
                  ),
                ],

                // Device Reliability Setup shortcut
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.battery_saver_outlined,
                      color: AppTheme.primaryTeal,
                    ),
                    title: const Text('Phone Reliability & Battery Checklist'),
                    subtitle: const Text(
                      'Configure background location & Xiaomi/Honor/Samsung battery exemption',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const OemSetupScreen()),
                    ),
                  ),
                ),

                // Quick offline queue demo test (visible only if desired; kept minimal)
                if (isDemo && onShift) ...[
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () async {
                      await ref.read(offlineQueueProvider).enqueue(
                        type: QueuedActionType.locationPoint,
                        payload: {
                          'lat': 30.0444,
                          'lng': 31.2119,
                          'accuracy_m': 20,
                          'battery_pct': 76,
                          'source': LocationSource.periodic.dbValue,
                          'is_mock': false,
                        },
                      );
                      ref.read(dataRefreshProvider.notifier).bump();
                    },
                    icon: const Icon(Icons.wifi_off, size: 16),
                    label: const Text('Simulate Queued Offline Point (Demo)'),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
