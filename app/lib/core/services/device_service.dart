import 'package:battery_plus/battery_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/models.dart';

class DeviceService {
  DeviceService({Battery? battery}) : _battery = battery ?? Battery();

  static const _deviceIdKey = 'wt_installation_device_id';
  final Battery _battery;

  Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_deviceIdKey);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await prefs.setString(_deviceIdKey, id);
    }
    return id;
  }

  Future<int?> getBatteryLevel() async {
    try {
      return await _battery.batteryLevel
          .timeout(const Duration(milliseconds: 300));
    } catch (_) {
      return null;
    }
  }

  Future<DeviceHealth> inspectDeviceHealth() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final locPerm = await Geolocator.checkPermission();
      final locGranted = locPerm == LocationPermission.always ||
          locPerm == LocationPermission.whileInUse;
      final bgGranted = locPerm == LocationPermission.always;
      final notifStatus = await Permission.notification.status;
      final batteryOptStatus =
          await Permission.ignoreBatteryOptimizations.status;

      return DeviceHealth(
        locationServiceEnabled: serviceEnabled,
        locationPermissionGranted: locGranted,
        backgroundLocationGranted: bgGranted,
        notificationsGranted: notifStatus.isGranted,
        batteryOptimizationIgnored: batteryOptStatus.isGranted,
        updatedAt: DateTime.now(),
      );
    } catch (_) {
      // Safe default on desktop/test environments where platform channels aren't mocked
      return DeviceHealth(updatedAt: DateTime.now());
    }
  }
}
