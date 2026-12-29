import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../core/config/runtime_config_service.dart';
import '../core/services/device_service.dart';
import '../core/services/geofence_monitor_service.dart';
import '../core/services/location_service.dart';
import '../core/services/offline_queue_service.dart';
import '../core/services/push_service.dart';
import '../core/services/shift_foreground_service.dart';
import '../data/demo/demo_work_tracker_repository.dart';
import '../data/supabase/supabase_work_tracker_repository.dart';
import '../domain/models/enums.dart';
import '../domain/models/models.dart';
import '../domain/repositories/work_tracker_repository.dart';

final runtimeConfigServiceProvider = Provider<RuntimeConfigService>(
  (ref) => const RuntimeConfigService(),
);

final initialRuntimeConfigProvider = Provider<RuntimeBackendConfig>(
  (ref) => RuntimeBackendConfig(
    supabaseUrl: AppConfig.supabaseUrl,
    supabaseAnonKey: AppConfig.supabaseAnonKey,
    useDemoMode: !AppConfig.isSupabaseConfigured,
  ),
);

/// Holds the active backend configuration (editable directly from the app UX).
class RuntimeConfigController extends Notifier<RuntimeBackendConfig> {
  @override
  RuntimeBackendConfig build() => ref.watch(initialRuntimeConfigProvider);

  Future<void> saveLiveSupabase({
    required String url,
    required String anonKey,
    bool initializeClient = true,
  }) async {
    final next = RuntimeBackendConfig(
      supabaseUrl: url.trim().replaceAll(RegExp(r'/+$'), ''),
      supabaseAnonKey: anonKey.trim(),
      useDemoMode: false,
    );
    final svc = ref.read(runtimeConfigServiceProvider);
    if (initializeClient) {
      await svc.ensureSupabaseInitialized(next);
    }
    await svc.save(next);
    state = next;
  }

  Future<void> setDemoMode(bool demoMode) async {
    final next = state.copyWith(useDemoMode: demoMode);
    final svc = ref.read(runtimeConfigServiceProvider);
    if (next.isLiveMode) {
      await svc.ensureSupabaseInitialized(next);
    }
    await svc.save(next);
    state = next;
  }

  Future<void> clearSavedConfig() async {
    await ref.read(runtimeConfigServiceProvider).clearSavedCredentials();
    state = const RuntimeBackendConfig(
      supabaseUrl: '',
      supabaseAnonKey: '',
      useDemoMode: true,
    );
  }
}

final runtimeConfigProvider =
    NotifierProvider<RuntimeConfigController, RuntimeBackendConfig>(
  RuntimeConfigController.new,
);

final isDemoModeProvider = Provider<bool>(
  (ref) => !ref.watch(runtimeConfigProvider).isLiveMode,
);

/// Keeps a singleton Demo repository instance across auth switches during a session.
final demoRepositoryProvider = Provider<DemoWorkTrackerRepository>(
  (ref) => DemoWorkTrackerRepository(),
);

final repositoryProvider = Provider<WorkTrackerRepository>((ref) {
  final config = ref.watch(runtimeConfigProvider);
  if (!config.isLiveMode || !Supabase.instance.isInitialized) {
    return ref.watch(demoRepositoryProvider);
  }
  return SupabaseWorkTrackerRepository(Supabase.instance.client);
});

final deviceServiceProvider = Provider<DeviceService>((ref) => DeviceService());

final locationServiceProvider =
    Provider<LocationService>((ref) => const LocationService());

final geofenceMonitorProvider =
    Provider<GeofenceMonitorService>((ref) => GeofenceMonitorService());

final offlineQueueProvider = Provider<OfflineQueueService>((ref) {
  final service = OfflineQueueService();
  ref.onDispose(service.dispose);
  return service;
});

final shiftForegroundServiceProvider = Provider<ShiftForegroundService>((ref) {
  final service = ShiftForegroundService(
    deviceService: ref.watch(deviceServiceProvider),
    locationService: ref.watch(locationServiceProvider),
    offlineQueue: ref.watch(offlineQueueProvider),
  );
  ref.onDispose(() {
    service.stop();
  });
  return service;
});

final pushServiceProvider = Provider<PushService>((ref) {
  final service = PushService(
    deviceService: ref.watch(deviceServiceProvider),
    locationService: ref.watch(locationServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Represents the current signed-in session state.
class AuthState {
  const AuthState({
    this.profile,
    this.loading = false,
    this.error,
    this.kickedByNewDevice = false,
  });

  final UserProfile? profile;
  final bool loading;
  final String? error;
  final bool kickedByNewDevice;

  bool get isAuthenticated => profile != null;
  bool get needsConsent =>
      profile != null &&
      profile!.role == UserRole.staff &&
      !profile!.hasConsented;

  AuthState copyWith({
    UserProfile? profile,
    bool clearProfile = false,
    bool? loading,
    String? error,
    bool clearError = false,
    bool? kickedByNewDevice,
  }) =>
      AuthState(
        profile: clearProfile ? null : (profile ?? this.profile),
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        kickedByNewDevice: kickedByNewDevice ?? this.kickedByNewDevice,
      );
}

class AuthController extends Notifier<AuthState> {
  StreamSubscription<String?>? _deviceSub;

  @override
  AuthState build() {
    ref.onDispose(() => _deviceSub?.cancel());
    return const AuthState();
  }

  Future<void> restoreSession() async {
    final repo = ref.read(repositoryProvider);
    state = state.copyWith(loading: true, clearError: true);
    try {
      final profile = await repo.getCurrentProfile();
      if (profile != null) {
        final deviceId =
            await ref.read(deviceServiceProvider).getOrCreateDeviceId();
        _watchSingleDevice(repo, profile.id, deviceId);
        ref.read(offlineQueueProvider).startAutoFlush(repo);
        await ref.read(offlineQueueProvider).flush(repo);
      }
      state = AuthState(profile: profile);
    } catch (e) {
      state = AuthState(error: e.toString());
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    final repo = ref.read(repositoryProvider);
    state = state.copyWith(
      loading: true,
      clearError: true,
      kickedByNewDevice: false,
    );
    try {
      final deviceId =
          await ref.read(deviceServiceProvider).getOrCreateDeviceId();
      final fcmToken = await ref.read(pushServiceProvider).initialize(
            repo: repo,
            isDemoMode: repo.isDemoMode,
          );
      final profile = await repo.signIn(
        email: email,
        password: password,
        deviceId: deviceId,
        fcmToken: fcmToken,
      );
      _watchSingleDevice(repo, profile.id, deviceId);
      ref.read(offlineQueueProvider).startAutoFlush(repo);
      await ref.read(offlineQueueProvider).flush(repo);
      state = AuthState(profile: profile);
    } catch (e) {
      state = state.copyWith(
        loading: false,
        error: e.toString().replaceFirst('Bad state: ', ''),
      );
    }
  }

  void _watchSingleDevice(
    WorkTrackerRepository repo,
    String userId,
    String localDeviceId,
  ) {
    _deviceSub?.cancel();
    _deviceSub = repo.watchActiveDeviceId(userId).listen((serverDeviceId) {
      if (serverDeviceId != null &&
          serverDeviceId.isNotEmpty &&
          serverDeviceId != localDeviceId &&
          state.isAuthenticated) {
        signOut(kickedByNewDevice: true);
      }
    });
  }

  Future<void> acceptConsent() async {
    final repo = ref.read(repositoryProvider);
    state = state.copyWith(loading: true, clearError: true);
    try {
      await repo.recordConsent(AppConfig.consentVersion);
      final updated = await repo.getCurrentProfile();
      state = AuthState(profile: updated);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> refreshProfile() async {
    final repo = ref.read(repositoryProvider);
    final updated = await repo.getCurrentProfile();
    state = state.copyWith(profile: updated);
  }

  Future<void> signOut({bool kickedByNewDevice = false}) async {
    _deviceSub?.cancel();
    await ref.read(shiftForegroundServiceProvider).stop();
    await ref.read(repositoryProvider).signOut();
    state = AuthState(kickedByNewDevice: kickedByNewDevice);
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

/// Bump this counter whenever mutations happen so data providers refresh cleanly.
class DataRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final dataRefreshProvider = NotifierProvider<DataRefreshNotifier, int>(
  DataRefreshNotifier.new,
);

final teamProvider = FutureProvider<Team>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getTeam();
});

final hqLocationsProvider = FutureProvider<List<HqLocation>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getHqLocations();
});

final shiftTemplatesProvider = FutureProvider<List<ShiftTemplate>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getShiftTemplates();
});

final teamStaffProvider = FutureProvider<List<UserProfile>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getTeamStaff();
});

final shiftsProvider = FutureProvider<List<Shift>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getShifts();
});

final visitsProvider = FutureProvider<List<Visit>>((ref) async {
  ref.watch(dataRefreshProvider);
  final profile = ref.watch(authProvider).profile;
  final staffFilter =
      profile?.role == UserRole.staff ? profile!.id : null;
  return ref.watch(repositoryProvider).getVisits(staffId: staffFilter);
});

final recentPingsProvider = FutureProvider<List<PingRequest>>((ref) async {
  ref.watch(dataRefreshProvider);
  final profile = ref.watch(authProvider).profile;
  final staffFilter =
      profile?.role == UserRole.staff ? profile!.id : null;
  return ref.watch(repositoryProvider).getRecentPings(staffId: staffFilter);
});

final notificationsProvider =
    FutureProvider<List<AppNotification>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getNotifications();
});

final unreadNotificationsCountProvider = Provider<int>((ref) {
  final asyncList = ref.watch(notificationsProvider);
  return asyncList.maybeWhen(
    data: (items) => items.where((n) => n.isUnread).length,
    orElse: () => 0,
  );
});

final auditLogsProvider = FutureProvider<List<AuditLogEntry>>((ref) async {
  ref.watch(dataRefreshProvider);
  return ref.watch(repositoryProvider).getAuditLogs();
});

final staffTodayShiftProvider = FutureProvider<Shift?>((ref) async {
  ref.watch(dataRefreshProvider);
  final profile = ref.watch(authProvider).profile;
  if (profile == null) return null;
  return ref.watch(repositoryProvider).getTodayShiftForStaff(profile.id);
});

final staffShareHistoryProvider =
    FutureProvider<List<LocationPoint>>((ref) async {
  ref.watch(dataRefreshProvider);
  final profile = ref.watch(authProvider).profile;
  if (profile == null) return const [];
  return ref.watch(repositoryProvider).getLocationHistory(staffId: profile.id);
});

final offlineQueueCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRefreshProvider);
  final items = await ref.watch(offlineQueueProvider).getPending();
  return items.length;
});
