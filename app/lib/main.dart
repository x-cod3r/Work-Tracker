import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/runtime_config_service.dart';
import 'core/services/shift_foreground_service.dart';
import 'providers/app_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ShiftForegroundService.initForegroundTask();

  const configService = RuntimeConfigService();
  var initialConfig = await configService.load();

  if (initialConfig.isLiveMode) {
    try {
      await configService.ensureSupabaseInitialized(initialConfig);
    } catch (_) {
      // Fall back to Demo Mode if saved credentials fail to initialize at boot
      initialConfig = initialConfig.copyWith(useDemoMode: true);
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        initialRuntimeConfigProvider.overrideWithValue(initialConfig),
      ],
      child: const WorkTrackerApp(),
    ),
  );
}
