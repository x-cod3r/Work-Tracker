import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/enums.dart';
import '../../domain/repositories/work_tracker_repository.dart';

enum QueuedActionType { locationPoint, geofenceEvent, visitStatus }

class QueuedAction {
  const QueuedAction({
    required this.id,
    required this.type,
    required this.payload,
    required this.recordedAt,
    this.retryCount = 0,
    this.nextAttemptAt,
  });

  final String id;
  final QueuedActionType type;
  final Map<String, dynamic> payload;
  final DateTime recordedAt;
  final int retryCount;
  final DateTime? nextAttemptAt;

  QueuedAction withRetryFailure(DateTime now) {
    final nextRetries = retryCount + 1;
    // Exponential backoff capped at 30 minutes
    final delaySec = math.min(1800, 15 * math.pow(2, nextRetries - 1).toInt());
    return QueuedAction(
      id: id,
      type: type,
      payload: payload,
      recordedAt: recordedAt,
      retryCount: nextRetries,
      nextAttemptAt: now.add(Duration(seconds: delaySec)),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'payload': payload,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
        'retry_count': retryCount,
        'next_attempt_at': nextAttemptAt?.toUtc().toIso8601String(),
      };

  factory QueuedAction.fromJson(Map<String, dynamic> m) => QueuedAction(
        id: m['id'].toString(),
        type: QueuedActionType.values.firstWhere(
          (e) => e.name == m['type'],
          orElse: () => QueuedActionType.locationPoint,
        ),
        payload: Map<String, dynamic>.from(m['payload'] as Map),
        recordedAt: DateTime.parse(m['recorded_at'].toString()),
        retryCount: (m['retry_count'] as num?)?.toInt() ?? 0,
        nextAttemptAt: m['next_attempt_at'] == null
            ? null
            : DateTime.tryParse(m['next_attempt_at'].toString()),
      );
}

/// Persistent offline queue that preserves original `recorded_at` timestamps
/// and flushes automatically with exponential backoff when connectivity returns.
class OfflineQueueService {
  OfflineQueueService({SharedPreferences? prefs}) : _injectedPrefs = prefs;

  static const _storageKey = 'wt_offline_sync_queue_v1';
  static const int maxRetries = 8;

  final SharedPreferences? _injectedPrefs;
  final _uuid = const Uuid();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _flushing = false;

  Future<SharedPreferences> get _prefs async =>
      _injectedPrefs ?? await SharedPreferences.getInstance();

  Future<List<QueuedAction>> getPending() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => QueuedAction.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _save(List<QueuedAction> items) async {
    final prefs = await _prefs;
    await prefs.setString(
      _storageKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> enqueue({
    required QueuedActionType type,
    required Map<String, dynamic> payload,
    DateTime? recordedAt,
  }) async {
    final items = List<QueuedAction>.from(await getPending());
    items.add(
      QueuedAction(
        id: _uuid.v4(),
        type: type,
        payload: payload,
        recordedAt: recordedAt ?? DateTime.now(),
      ),
    );
    await _save(items);
  }

  void startAutoFlush(WorkTrackerRepository repo) {
    _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) {
        flush(repo);
      }
    });
  }

  void dispose() {
    _connectivitySub?.cancel();
  }

  Future<int> flush(WorkTrackerRepository repo, {DateTime? now}) async {
    if (_flushing) return 0;
    _flushing = true;
    var flushedCount = 0;
    try {
      final refNow = now ?? DateTime.now();
      final pending = await getPending();
      if (pending.isEmpty) return 0;

      final remaining = <QueuedAction>[];
      for (final item in pending) {
        if (item.nextAttemptAt != null && refNow.isBefore(item.nextAttemptAt!)) {
          remaining.add(item);
          continue;
        }
        try {
          await _executeItem(repo, item);
          flushedCount++;
        } catch (_) {
          final updated = item.withRetryFailure(refNow);
          if (updated.retryCount <= maxRetries) {
            remaining.add(updated);
          }
        }
      }
      await _save(remaining);
      return flushedCount;
    } finally {
      _flushing = false;
    }
  }

  Future<void> _executeItem(
    WorkTrackerRepository repo,
    QueuedAction item,
  ) async {
    final p = item.payload;
    switch (item.type) {
      case QueuedActionType.locationPoint:
        await repo.submitLocationPoint(
          lat: (p['lat'] as num).toDouble(),
          lng: (p['lng'] as num).toDouble(),
          accuracyM: (p['accuracy_m'] as num).toDouble(),
          batteryPct: (p['battery_pct'] as num?)?.toInt(),
          source: LocationSource.fromDb(p['source']?.toString() ?? 'periodic'),
          isMock: p['is_mock'] == true,
          recordedAt: item.recordedAt,
        );
      case QueuedActionType.geofenceEvent:
        await repo.processGeofenceEvent(
          hqId: p['hq_id'].toString(),
          event: GeofenceEventType.fromDb(p['event'].toString()),
          lat: (p['lat'] as num).toDouble(),
          lng: (p['lng'] as num).toDouble(),
          accuracyM: (p['accuracy_m'] as num).toDouble(),
          batteryPct: (p['battery_pct'] as num?)?.toInt(),
          isMock: p['is_mock'] == true,
          wifiMatched: p['wifi_matched'] == true,
          recordedAt: item.recordedAt,
        );
      case QueuedActionType.visitStatus:
        await repo.updateVisitStatus(
          visitId: p['visit_id'].toString(),
          status: VisitStatus.fromDb(p['status'].toString()),
          cancelReason: p['cancel_reason']?.toString(),
          lat: (p['lat'] as num?)?.toDouble(),
          lng: (p['lng'] as num?)?.toDouble(),
          accuracyM: (p['accuracy_m'] as num?)?.toDouble(),
          batteryPct: (p['battery_pct'] as num?)?.toInt(),
          isMock: p['is_mock'] == true,
          recordedAt: item.recordedAt,
        );
    }
  }
}
