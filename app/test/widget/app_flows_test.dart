import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:work_tracker/app.dart';
import 'package:work_tracker/data/demo/demo_work_tracker_repository.dart';
import 'package:work_tracker/providers/app_providers.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        demoRepositoryProvider.overrideWithValue(DemoWorkTrackerRepository()),
      ],
      child: const WorkTrackerApp(),
    );
  }

  void setPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Senior Manager login, Team Board, Ping, and Attendance CSV export', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    expect(find.text('Work Tracker'), findsOneWidget);
    final mgrBtn = find.byKey(const Key('demo_manager_button'));
    await tester.ensureVisible(mgrBtn);
    await tester.tap(mgrBtn);
    await tester.pumpAndSettle();

    // Verify Live Team Board renders Cairo & Giza staff + Ping action
    expect(find.text('Live Team Board'), findsOneWidget);
    expect(find.text('Ahmed Hassan'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ping_btn_staff-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ping answered by Ahmed Hassan'), findsOneWidget);

    // Filter to Needs Attention and verify Mock GPS badge is surfaced
    final attentionChip = find.text('Needs Attention');
    await tester.ensureVisible(attentionChip);
    await tester.pumpAndSettle();
    await tester.tap(attentionChip);
    await tester.pumpAndSettle();
    expect(find.text('Mock GPS'), findsOneWidget);

    // Navigate to Attendance tab and export CSV
    await tester.tap(find.text('Attendance'));
    await tester.pumpAndSettle();
    expect(find.text('Attendance Sheet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('export_csv_button')));
    await tester.pumpAndSettle();
    expect(find.text('Attendance CSV Ready'), findsOneWidget);
  });

  testWidgets('New staff sees mandatory Privacy Consent gate before Shift screen', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    final newStaffBtn = find.byKey(const Key('demo_new_staff_button'));
    await tester.ensureVisible(newStaffBtn);
    await tester.tap(newStaffBtn);
    await tester.pumpAndSettle();

    expect(find.text('Privacy & Location Consent'), findsOneWidget);

    // Scroll to consent checkboxes and accept button
    final acceptBtnFinder = find.byKey(const Key('consent_accept_button'));
    await tester.scrollUntilVisible(acceptBtnFinder, 250);
    await tester.pumpAndSettle();

    final acceptBtn = tester.widget<FilledButton>(acceptBtnFinder);
    expect(acceptBtn.onPressed, isNull);

    await tester.tap(find.byKey(const Key('consent_checkbox_1')));
    await tester.tap(find.byKey(const Key('consent_checkbox_2')));
    await tester.pumpAndSettle();

    await tester.tap(acceptBtnFinder);
    await tester.pumpAndSettle();

    expect(find.text('My Shift'), findsOneWidget);
    expect(find.text('Off Shift — Zero Location Tracking'), findsOneWidget);
  });

  testWidgets('Field Staff updates Visit status and inspects Share History', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    final staffBtn = find.byKey(const Key('demo_staff_button'));
    await tester.ensureVisible(staffBtn);
    await tester.tap(staffBtn);
    await tester.pumpAndSettle();

    expect(find.text('On Shift — Location Sharing Active'), findsOneWidget);

    // Go to Visits tab and advance PT-1042 from In Visit -> Complete
    await tester.tap(find.text('Visits'));
    await tester.pumpAndSettle();
    expect(find.text('My Home Visits'), findsOneWidget);
    expect(find.text('Complete Visit'), findsOneWidget);

    await tester.tap(find.byKey(const Key('visit_next_btn_visit-1')));
    await tester.pumpAndSettle();
    expect(find.text('PT-1042 updated to Completed.'), findsOneWidget);

    // Inspect Share Log transparency tab
    await tester.tap(find.text('Share Log'));
    await tester.pumpAndSettle();
    expect(find.text('Location Share History'), findsOneWidget);
    expect(find.text('Manager Ping'), findsOneWidget);
  });

  testWidgets('User can open Backend Setup UX from Login and validate Supabase fields', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('login_configure_backend_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Backend & Connection Setup'), findsOneWidget);
    expect(find.text('Offline Demo Mode Active'), findsOneWidget);

    // Invalid URL shows validation error without crashing
    await tester.enterText(
      find.byKey(const Key('setup_supabase_url_field')),
      'http://invalid',
    );
    await tester.enterText(
      find.byKey(const Key('setup_supabase_key_field')),
      'short',
    );
    await tester.tap(find.byKey(const Key('setup_save_connect_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid https:// Supabase URL'), findsOneWidget);
    expect(
      find.text('Enter the full Supabase anon/publishable key'),
      findsOneWidget,
    );
  });
}
