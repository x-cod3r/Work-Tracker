import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'domain/models/enums.dart';
import 'features/auth/login_screen.dart';
import 'features/manager/manager_shell.dart';
import 'features/onboarding/consent_screen.dart';
import 'features/staff/staff_shell.dart';
import 'providers/app_providers.dart';

class WorkTrackerApp extends ConsumerStatefulWidget {
  const WorkTrackerApp({super.key});

  @override
  ConsumerState<WorkTrackerApp> createState() => _WorkTrackerAppState();
}

class _WorkTrackerAppState extends ConsumerState<WorkTrackerApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(authProvider.notifier).restoreSession());
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);

    Widget home;
    if (!auth.isAuthenticated) {
      home = const LoginScreen();
    } else if (auth.needsConsent) {
      home = const ConsentScreen();
    } else if (auth.profile!.role == UserRole.seniorManager) {
      home = const ManagerShell();
    } else {
      home = const StaffShell();
    }

    return MaterialApp(
      title: 'Work Tracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    );
  }
}
