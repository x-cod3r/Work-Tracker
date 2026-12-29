import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../../domain/models/enums.dart';

class LocationFixResult {
  const LocationFixResult({
    this.lat,
    this.lng,
    this.accuracyM,
    this.isMock = false,
    this.recordedAt,
    this.isLastKnownFallback = false,
    this.failureStatus,
    this.errorDetail,
  });

  final double? lat;
  final double? lng;
  final double? accuracyM;
  final bool isMock;
  final DateTime? recordedAt;
  final bool isLastKnownFallback;
  final PingStatus? failureStatus;
  final String? errorDetail;

  bool get isSuccess => lat != null && lng != null && failureStatus == null;
}

class LocationService {
  const LocationService();

  /// Acquires a fresh high-accuracy fix for Ping or Check-In (target <= 50 m,
  /// 30 s timeout), falling back to last-known position with its original age.
  Future<LocationFixResult> acquireFreshFix({
    Duration timeout = const Duration(seconds: 30),
    LocationAccuracy accuracy = LocationAccuracy.high,
  }) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        return const LocationFixResult(
          failureStatus: PingStatus.locationOff,
          errorDetail: 'Device location services are disabled.',
        );
      }

      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return const LocationFixResult(
          failureStatus: PingStatus.permissionDenied,
          errorDetail: 'Location permission is denied on this device.',
        );
      }

      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: accuracy,
            timeLimit: timeout,
          ),
        );
        return LocationFixResult(
          lat: pos.latitude,
          lng: pos.longitude,
          accuracyM: pos.accuracy,
          isMock: pos.isMocked,
          recordedAt: pos.timestamp,
        );
      } on TimeoutException {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          return LocationFixResult(
            lat: last.latitude,
            lng: last.longitude,
            accuracyM: last.accuracy,
            isMock: last.isMocked,
            recordedAt: last.timestamp,
            isLastKnownFallback: true,
          );
        }
        return const LocationFixResult(
          failureStatus: PingStatus.gpsTimeout,
          errorDetail: 'Timed out acquiring GPS fix within 30 seconds.',
        );
      }
    } catch (e) {
      return LocationFixResult(
        failureStatus: PingStatus.gpsTimeout,
        errorDetail: e.toString(),
      );
    }
  }

  /// Balanced-power fix used for optional 15/30-minute periodic shift tracking.
  Future<LocationFixResult> acquireBalancedFix() => acquireFreshFix(
        timeout: const Duration(seconds: 20),
        accuracy: LocationAccuracy.medium,
      );
}
