import 'dart:math' as math;

/// Pure-Dart geospatial and anti-spoofing utilities matching the Postgres RPC logic.
class GeoUtils {
  const GeoUtils._();

  static const double earthRadiusMeters = 6371000.0;
  static const double impossibleTravelThresholdKmh = 180.0;
  static const double impossibleTravelMinDistanceMeters = 1000.0;

  /// Calculates Haversine distance in meters between two WGS84 coordinates.
  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.pow(math.sin(dLng / 2), 2);
    final c = 2 * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
    return earthRadiusMeters * c;
  }

  /// Returns speed in km/h between two timed points, or null if timestamps are invalid.
  static double? speedKmh({
    required double lat1,
    required double lng1,
    required DateTime at1,
    required double lat2,
    required double lng2,
    required DateTime at2,
  }) {
    final dtSec = at2.difference(at1).inMilliseconds / 1000.0;
    if (dtSec <= 0) return null;
    final distM = distanceMeters(lat1, lng1, lat2, lng2);
    return (distM / 1000.0) / (dtSec / 3600.0);
  }

  /// Flags impossible travel (> 180 km/h over >= 1 km) to surface GPS spoofing.
  static bool isImpossibleTravel({
    required double lat1,
    required double lng1,
    required DateTime at1,
    required double lat2,
    required double lng2,
    required DateTime at2,
  }) {
    final distM = distanceMeters(lat1, lng1, lat2, lng2);
    if (distM < impossibleTravelMinDistanceMeters) return false;
    final kmh = speedKmh(
      lat1: lat1,
      lng1: lng1,
      at1: at1,
      lat2: lat2,
      lng2: lng2,
      at2: at2,
    );
    return kmh != null && kmh > impossibleTravelThresholdKmh;
  }

  /// Returns true when a GPS fix is accurate enough and inside the HQ geofence radius.
  static bool isInsideGeofence({
    required double lat,
    required double lng,
    required double accuracyMeters,
    required double hqLat,
    required double hqLng,
    required int radiusMeters,
  }) {
    if (accuracyMeters > radiusMeters) return false;
    final dist = distanceMeters(lat, lng, hqLat, hqLng);
    return dist <= radiusMeters;
  }

  static double _toRadians(double deg) => deg * (math.pi / 180.0);
}
