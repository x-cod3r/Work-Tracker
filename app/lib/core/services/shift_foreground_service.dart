import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../domain/models/enums.dart';
import '../../domain/models/models.dart';
import '../../domain/repositories/work_tracker_repository.dart';
import 'device_service.dart';
import 'location_service.dart';
import 'offline_queue_service.dart';

@pragma('vm:entry-point')
void startShiftCallback() {
  FlutterForegroundTask.setTaskHandler(_ShiftTaskHandler());
}

class _ShiftTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {
    FlutterForegroundTask.sendDataToMain({'tick': timestamp.toIso8601String()});
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// Manages the Android shift foreground service and battery-aware periodic
/// tracking (only active during an active shift, auto-pauses below 15% battery).
class ShiftForegroundService {
  ShiftForegroundService({
    required this.deviceService,
    required this.locationService,
    required this.offlineQueue,
  });

  final DeviceService deviceService;
  final LocationService locationService;
  final OfflineQueueService offlineQueue;

  Timer? _periodicTimer;
  bool _running = false;
  bool _pausedForLowBattery = false;

  bool get isRunning => _running;
  bool get isPausedForLowBattery => _pausedForLowBattery;

  static void initForegroundTask() {
    if (!Platform.isAndroid) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'work_tracker_shift_channel',
        channelName: 'Active Shift Tracking',
        channelDescription:
            'Shown while you are on shift so manager pings and attendance work reliably.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  Future<void> startForShift({
    required WorkTrackerRepository repo,
    required Team team,
    required Shift shift,
  }) async {
    if (!shift.isActive) {
      await stop();
      return;
    }

    _running = true;
    _pausedForLowBattery = false;

    if (Platform.isAndroid) {
      try {
        final isRunningService = await FlutterForegroundTask.isRunningService;
        if (!isRunningService) {
          await FlutterForegroundTask.startService(
            serviceId: 4001,
            notificationTitle: 'Work Tracker — On Shift',
            notificationText:
                'Attendance & on-demand ping active until your shift ends.',
            callback: startShiftCallback,
          );
        }
      } catch (_) {
        // Ignore in headless test runs
      }
    }

    _periodicTimer?.cancel();
    final periodicEnabled =
        shift.periodicTrackingEnabled ?? team.defaultPeriodicTracking;
    if (periodicEnabled) {
      final intervalMin =
          shift.periodicIntervalMin ?? team.defaultPeriodicIntervalMin;
      _periodicTimer = Timer.periodic(
        Duration(minutes: intervalMin),
        (_) => _runPeriodicSample(repo, team),
      );
    }
  }

  Future<void> _runPeriodicSample(
    WorkTrackerRepository repo,
    Team team,
  ) async {
    final battery = await deviceService.getBatteryLevel();
    if (battery != null && battery <= team.lowBatteryThresholdPct) {
      if (!_pausedForLowBattery) {
        _pausedForLowBattery = true;
        try {
          await repo.notifyLowBatteryPause(battery);
        } catch (_) {}
      }
      return;
    }
    _pausedForLowBattery = false;

    final fix = await locationService.acquireBalancedFix();
    if (!fix.isSuccess) return;

    try {
      await repo.submitLocationPoint(
        lat: fix.lat!,
        lng: fix.lng!,
        accuracyM: fix.accuracyM ?? 35,
        batteryPct: battery,
        source: LocationSource.periodic,
        isMock: fix.isMock,
        recordedAt: fix.recordedAt ?? DateTime.now(),
      );
    } catch (_) {
      await offlineQueue.enqueue(
        type: QueuedActionType.locationPoint,
        recordedAt: fix.recordedAt ?? DateTime.now(),
        payload: {
          'lat': fix.lat,
          'lng': fix.lng,
          'accuracy_m': fix.accuracyM ?? 35,
          'battery_pct': battery,
          'source': LocationSource.periodic.dbValue,
          'is_mock': fix.isMock,
        },
      );
    }
  }

  Future<void> stop() async {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _running = false;
    _pausedForLowBattery = false;
    if (Platform.isAndroid) {
      try {
        if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
      } catch (_) {}
    }
  }
}
