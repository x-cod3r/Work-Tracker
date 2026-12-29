import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:work_tracker/core/services/geofence_monitor_service.dart';
import 'package:work_tracker/core/services/offline_queue_service.dart';
import 'package:work_tracker/core/utils/csv_exporter.dart';
import 'package:work_tracker/core/utils/geo_utils.dart';
import 'package:work_tracker/data/demo/demo_work_tracker_repository.dart';
import 'package:work_tracker/domain/models/enums.dart';
import 'package:work_tracker/domain/models/models.dart';

void main() {
  group('GeoUtils', () {
    test('calculates distance between Maadi HQ and Dokki accurately (~10 km)', () {
      final dist = GeoUtils.distanceMeters(29.9602, 31.2569, 30.0444, 31.2119);
      expect(dist, greaterThan(9500));
      expect(dist, lessThan(11500));
    });

    test('enforces 500m HQ geofence and rejects poor accuracy > radius', () {
      expect(
        GeoUtils.isInsideGeofence(
          lat: 29.9610,
          lng: 31.2572,
          accuracyMeters: 25,
          hqLat: 29.9602,
          hqLng: 31.2569,
          radiusMeters: 500,
        ),
        isTrue,
      );

      // Accuracy 650m > 500m radius must be rejected even if coordinates are at HQ
      expect(
        GeoUtils.isInsideGeofence(
          lat: 29.9602,
          lng: 31.2569,
          accuracyMeters: 650,
          hqLat: 29.9602,
          hqLng: 31.2569,
          radiusMeters: 500,
        ),
        isFalse,
      );
    });

    test('flags impossible travel (>180 km/h over >=1 km) and ignores short jitter', () {
      final t1 = DateTime(2026, 12, 29, 10, 0, 0);
      final t2 = DateTime(2026, 12, 29, 10, 1, 0); // 1 minute later
      // ~10 km in 1 minute = ~600 km/h -> impossible travel
      expect(
        GeoUtils.isImpossibleTravel(
          lat1: 29.9602,
          lng1: 31.2569,
          at1: t1,
          lat2: 30.0444,
          lng2: 31.2119,
          at2: t2,
        ),
        isTrue,
      );

      // ~100 m jitter in 1 second -> ignored because distance < 1 km
      expect(
        GeoUtils.isImpossibleTravel(
          lat1: 29.9602,
          lng1: 31.2569,
          at1: t1,
          lat2: 29.9610,
          lng2: 31.2569,
          at2: t1.add(const Duration(seconds: 1)),
        ),
        isFalse,
      );
    });
  });

  group('GeofenceMonitorService', () {
    const team = Team(id: 't1', name: 'Cairo', checkinWindowBeforeMin: 60);
    const hq = HqLocation(
      id: 'hq-1',
      teamId: 't1',
      name: 'Maadi HQ',
      lat: 29.9602,
      lng: 31.2569,
      radiusM: 500,
    );
    final shift = Shift(
      id: 's1',
      teamId: 't1',
      staffId: 'u1',
      shiftDate: DateTime(2026, 12, 29),
      plannedStart: DateTime(2026, 12, 29, 8, 0),
      plannedEnd: DateTime(2026, 12, 29, 16, 0),
      status: ShiftStatus.scheduled,
    );

    test('discards events outside shift window on-device', () {
      final monitor = GeofenceMonitorService();
      final decision = monitor.evaluateFix(
        hq: hq,
        shift: shift,
        team: team,
        lat: 29.9602,
        lng: 31.2569,
        accuracyM: 15,
        timestamp: DateTime(2026, 12, 29, 5, 0), // 3 hours before shift
      );
      expect(decision.shouldUpload, isFalse);
      expect(decision.rejectReason, 'outside_shift_window');
    });

    test('accepts ENTER inside window and debounces flapping within 5 minutes', () {
      final monitor = GeofenceMonitorService();
      final tEnter = DateTime(2026, 12, 29, 7, 50);
      final d1 = monitor.evaluateFix(
        hq: hq,
        shift: shift,
        team: team,
        lat: 29.9602,
        lng: 31.2569,
        accuracyM: 20,
        timestamp: tEnter,
      );
      expect(d1.shouldUpload, isTrue);
      expect(d1.event, GeofenceEventType.enter);

      // Exit 1 minute later
      final dExit = monitor.evaluateFix(
        hq: hq,
        shift: shift,
        team: team,
        lat: 29.9750,
        lng: 31.2569,
        accuracyM: 20,
        timestamp: tEnter.add(const Duration(minutes: 1)),
      );
      expect(dExit.shouldUpload, isTrue);
      expect(dExit.event, GeofenceEventType.exit);

      // Re-enter 2 minutes after first ENTER -> debounced (< 5 min)
      final dFlap = monitor.evaluateFix(
        hq: hq,
        shift: shift,
        team: team,
        lat: 29.9602,
        lng: 31.2569,
        accuracyM: 20,
        timestamp: tEnter.add(const Duration(minutes: 2)),
      );
      expect(dFlap.shouldUpload, isFalse);
      expect(dFlap.rejectReason, 'debounced_within_5m');
    });
  });

  group('CsvExporter', () {
    test('escapes commas/quotes and computes worked hours', () {
      final profiles = {
        'staff-1': const UserProfile(
          id: 'staff-1',
          teamId: 't1',
          name: 'Hassan, Ahmed',
          email: 'ahmed@example.com',
          role: UserRole.staff,
        ),
      };
      final shifts = [
        Shift(
          id: 's1',
          teamId: 't1',
          staffId: 'staff-1',
          shiftDate: DateTime(2026, 12, 29),
          plannedStart: DateTime(2026, 12, 29, 8, 0),
          plannedEnd: DateTime(2026, 12, 29, 16, 0),
          checkInAt: DateTime(2026, 12, 29, 8, 0),
          checkInMethod: AttendanceMethod.geofence,
          checkOutAt: DateTime(2026, 12, 29, 16, 30),
          checkOutMethod: AttendanceMethod.manual,
          status: ShiftStatus.completed,
          overrideReason: 'Confirmed "late" exit',
        ),
      ];

      final csv = CsvExporter.buildAttendanceCsv(
        shifts: shifts,
        profilesById: profiles,
      );
      expect(csv, contains('"Hassan, Ahmed"'));
      expect(csv, contains('8.50'));
      expect(csv, contains('"Confirmed ""late"" exit"'));
    });
  });

  group('OfflineQueueService & DemoRepository Privacy/Rate Limits', () {
    test('preserves original recordedAt timestamp when flushing queued points', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final queue = OfflineQueueService(prefs: prefs);
      final repo = DemoWorkTrackerRepository();
      await repo.signIn(
        email: DemoWorkTrackerRepository.staffEmail,
        password: DemoWorkTrackerRepository.demoPassword,
        deviceId: 'dev-test-1',
      );

      final originalTime = DateTime.now().subtract(const Duration(minutes: 12));
      await queue.enqueue(
        type: QueuedActionType.locationPoint,
        recordedAt: originalTime,
        payload: {
          'lat': 30.0500,
          'lng': 31.2200,
          'accuracy_m': 19,
          'battery_pct': 70,
          'source': LocationSource.periodic.dbValue,
          'is_mock': false,
        },
      );

      expect((await queue.getPending()).length, 1);
      final flushed = await queue.flush(repo);
      expect(flushed, 1);
      expect((await queue.getPending()).length, 0);

      final history = await repo.getLocationHistory(staffId: 'staff-1');
      expect(history.first.recordedAt.toUtc().minute, originalTime.toUtc().minute);
    });

    test('enforces 60s ping rate limit and rejects location upload outside shift', () async {
      final repo = DemoWorkTrackerRepository();
      await repo.signIn(
        email: DemoWorkTrackerRepository.managerEmail,
        password: DemoWorkTrackerRepository.demoPassword,
        deviceId: 'mgr-dev-1',
      );

      final firstPing = await repo.pingStaff('staff-1');
      expect(firstPing.status, PingStatus.answered);
      await expectLater(
        () => repo.pingStaff('staff-1'),
        throwsStateError,
      );

      // Staff without active shift (staff-5 is still scheduled) cannot upload location
      await repo.signIn(
        email: 'omar.k@homecare-eg.demo',
        password: DemoWorkTrackerRepository.demoPassword,
        deviceId: 'dev-omar-01',
      );
      await expectLater(
        () => repo.submitLocationPoint(lat: 30.0, lng: 31.2, accuracyM: 15),
        throwsStateError,
      );
    });
  });
}
