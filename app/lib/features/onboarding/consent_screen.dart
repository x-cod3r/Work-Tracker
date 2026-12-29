import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_providers.dart';

/// Mandatory first-run privacy & location consent gate (§4.1 & §8).
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _understoodShiftOnly = false;
  bool _understoodRetention = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final canAccept =
        _understoodShiftOnly && _understoodRetention && !auth.loading;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy & Location Consent'),
        actions: [
          TextButton(
            onPressed: () => ref.read(authProvider.notifier).signOut(),
            child: const Text('Sign Out'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.primaryTeal.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppTheme.primaryTeal.withValues(alpha: 0.25),
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.privacy_tip_outlined, color: AppTheme.primaryTeal),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Shift-Only Location Transparency',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Before requesting any location permission, please review exactly how Work Tracker uses your location during shifts.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _ConsentItem(
              icon: Icons.schedule,
              title: 'When location is collected',
              body:
                  'Strictly during your scheduled shift window (HQ 500 m check-in/out, on-demand manager Pings, visit status stamps, and optional 15–30 min shift updates if enabled). Outside shift hours, tracking stops completely and any stray geofence event is discarded on your phone.',
            ),
            const _ConsentItem(
              icon: Icons.location_searching,
              title: 'What data is collected',
              body:
                  'GPS coordinates, accuracy radius, timestamp, battery percentage, and Android mock-location flag. No patient names or medical records are collected.',
            ),
            const _ConsentItem(
              icon: Icons.visibility_outlined,
              title: 'Who sees it & your transparency log',
              body:
                  'Only your authorized Senior Manager can view your on-shift location. Every single point and Ping shared from your device is visible to you inside the "Share History" tab.',
            ),
            const _ConsentItem(
              icon: Icons.delete_sweep_outlined,
              title: 'Retention & Egyptian Data Protection',
              body:
                  'Raw location points are automatically deleted after 90 days (configurable by operations). Attendance summaries are retained for payroll records in compliance with Egyptian Personal Data Protection Law (Law No. 151/2020).',
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  CheckboxListTile(
                    key: const Key('consent_checkbox_1'),
                    value: _understoodShiftOnly,
                    onChanged: (v) =>
                        setState(() => _understoodShiftOnly = v ?? false),
                    title: const Text(
                      'I understand location is shared only during my scheduled shifts for HQ check-in, Pings, and visit updates.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                  const Divider(height: 1),
                  CheckboxListTile(
                    key: const Key('consent_checkbox_2'),
                    value: _understoodRetention,
                    onChanged: (v) =>
                        setState(() => _understoodRetention = v ?? false),
                    title: const Text(
                      'I consent to recording this agreement (version ${AppConfig.consentVersion}) and know I can review my Share History anytime.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('consent_accept_button'),
              onPressed: canAccept
                  ? () => ref.read(authProvider.notifier).acceptConsent()
                  : null,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('I Agree & Continue'),
            ),
            const SizedBox(height: 8),
            Text(
              'Data Controller: Cairo & Giza Home Care Operations • Policy ${AppConfig.consentVersion}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsentItem extends StatelessWidget {
  const _ConsentItem({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppTheme.primaryTeal),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
