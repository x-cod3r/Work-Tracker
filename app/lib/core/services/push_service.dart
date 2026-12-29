import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../domain/models/enums.dart';
import '../../domain/repositories/work_tracker_repository.dart';
import 'device_service.dart';
import 'location_service.dart';

/// Top-level FCM background handler (must be a top-level function for Android isolate).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    return;
  }
  // High-priority ping wake-ups are routed into PushService when the app isolate
  // is running via foreground shift service, or surfaced as a local indicator.
}

class PushService {
  PushService({
    required this.deviceService,
    required this.locationService,
  });

  final DeviceService deviceService;
  final LocationService locationService;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _firebaseReady = false;
  String? _latestToken;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<String>? _tokenRefreshSub;

  Future<String?> initialize({
    required WorkTrackerRepository repo,
    required bool isDemoMode,
  }) async {
    await _initLocalNotifications();
    if (isDemoMode) return 'demo-fcm-token';

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseReady = true;
    } catch (_) {
      // Firebase google-services.json not provisioned yet; skip push gracefully.
      _firebaseReady = false;
      return null;
    }

    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    _onMessageSub?.cancel();
    _onMessageSub = FirebaseMessaging.onMessage.listen((msg) {
      handleIncomingMessage(msg.data, repo, notification: msg.notification);
    });

    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = messaging.onRegistered.listen((token) {
      _latestToken = token;
      repo.syncFcmToken(token).catchError((_) {});
    });

    try {
      await messaging.register();
      return _latestToken;
    } catch (_) {
      return null;
    }
  }

  Future<void> _initLocalNotifications() async {
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _localNotifications.initialize(
        settings: const InitializationSettings(android: androidInit),
      );
    } catch (_) {
      // Ignore in widget test environments
    }
  }

  /// Handles high-priority `type=ping` messages by enforcing shift-active +
  /// consent checks, acquiring a fresh GPS fix (<= 50m target, 30s timeout),
  /// and submitting either the fix or an explicit failure state.
  Future<void> handleIncomingMessage(
    Map<String, dynamic> data,
    WorkTrackerRepository repo, {
    RemoteNotification? notification,
  }) async {
    if (data['type'] == 'ping') {
      final pingId = data['ping_id']?.toString();
      if (pingId == null || pingId.isEmpty) return;
      await respondToPing(pingId: pingId, repo: repo);
      return;
    }

    if (notification != null) {
      await showLocalAlert(
        title: notification.title ?? 'Work Tracker',
        body: notification.body ?? '',
      );
    }
  }

  Future<void> respondToPing({
    required String pingId,
    required WorkTrackerRepository repo,
  }) async {
    final profile = await repo.getCurrentProfile();
    if (profile == null || !profile.hasConsented) {
      await repo.submitPingResponse(
        pingId: pingId,
        status: PingStatus.outsideShift,
        errorDetail: 'No active consented session.',
      );
      return;
    }

    final shift = await repo.getTodayShiftForStaff(profile.id);
    if (shift == null || !shift.isActive) {
      await repo.submitPingResponse(
        pingId: pingId,
        status: PingStatus.outsideShift,
        errorDetail: 'Staff is outside active shift hours.',
      );
      return;
    }

    final battery = await deviceService.getBatteryLevel();
    final fix = await locationService.acquireFreshFix();

    if (!fix.isSuccess) {
      await repo.submitPingResponse(
        pingId: pingId,
        status: fix.failureStatus ?? PingStatus.gpsTimeout,
        batteryPct: battery,
        errorDetail: fix.errorDetail,
      );
      return;
    }

    await repo.submitPingResponse(
      pingId: pingId,
      status: PingStatus.answered,
      lat: fix.lat,
      lng: fix.lng,
      accuracyM: fix.accuracyM,
      batteryPct: battery,
      isMock: fix.isMock,
      recordedAt: fix.recordedAt ?? DateTime.now(),
      errorDetail: fix.isLastKnownFallback
          ? 'Returned last known fix (fresh GPS timed out)'
          : null,
    );

    await showLocalAlert(
      title: 'Location shared with Senior Manager',
      body: 'Responded to on-shift Ping. View full log in Share History.',
    );
  }

  Future<void> showLocalAlert({
    required String title,
    required String body,
  }) async {
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'work_tracker_alerts',
          'Work Tracker Alerts',
          channelDescription: 'Attendance, ping, and home visit alerts',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      );
      await _localNotifications.show(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {}
  }

  bool get isFirebaseReady => _firebaseReady;

  void dispose() {
    _onMessageSub?.cancel();
    _tokenRefreshSub?.cancel();
  }
}
