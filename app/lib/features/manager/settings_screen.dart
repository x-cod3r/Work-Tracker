import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/models.dart';
import '../../providers/app_providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _saving = false;

  Future<void> _editHqDialog(HqLocation hq) async {
    final nameCtrl = TextEditingController(text: hq.name);
    final latCtrl = TextEditingController(text: hq.lat.toString());
    final lngCtrl = TextEditingController(text: hq.lng.toString());
    final radiusCtrl = TextEditingController(text: hq.radiusM.toString());
    final wifiCtrl = TextEditingController(text: hq.wifiSsids.join(', '));

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit HQ Geofence'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'HQ Name'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: latCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Latitude'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: lngCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Longitude'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: radiusCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Geofence Radius (meters)',
                  helperText: 'Default owner decision: 500 m',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: wifiCtrl,
                decoration: const InputDecoration(
                  labelText: 'HQ Wi-Fi SSIDs (comma separated)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final lat = double.tryParse(latCtrl.text.trim()) ?? hq.lat;
              final lng = double.tryParse(lngCtrl.text.trim()) ?? hq.lng;
              final radius = (int.tryParse(radiusCtrl.text.trim()) ?? 500)
                  .clamp(50, 5000);
              final ssids = wifiCtrl.text
                  .split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList();
              await ref.read(repositoryProvider).saveHqLocation(
                    hq.copyWith(
                      name: nameCtrl.text.trim(),
                      lat: lat,
                      lng: lng,
                      radiusM: radius,
                      wifiSsids: ssids,
                    ),
                  );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save HQ'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();
    radiusCtrl.dispose();
    wifiCtrl.dispose();
    if (saved == true) {
      ref.read(dataRefreshProvider.notifier).bump();
    }
  }

  Future<void> _updateTeam(Team updated) async {
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).updateTeam(updated);
      ref.read(dataRefreshProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Team settings saved.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teamAsync = ref.watch(teamProvider);
    final hqsAsync = ref.watch(hqLocationsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('HQ & Team Settings')),
      body: teamAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (team) {
          final hqs = hqsAsync.value ?? const <HqLocation>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Headquarters Geofence Locations',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  TextButton.icon(
                    key: const Key('settings_add_hq_btn'),
                    onPressed: () => _editHqDialog(
                      HqLocation(
                        id: '',
                        teamId: team.id,
                        name: '',
                        lat: 30.0444,
                        lng: 31.2357,
                        radiusM: 500,
                      ),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('Add HQ'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final hq in hqs)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppTheme.primaryTeal,
                      child: Icon(Icons.apartment, color: Colors.white),
                    ),
                    title: Text(
                      hq.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Radius: ${hq.radiusM} m • (${hq.lat.toStringAsFixed(4)}, ${hq.lng.toStringAsFixed(4)})'
                      '${hq.wifiSsids.isNotEmpty ? '\nWi-Fi: ${hq.wifiSsids.join(', ')}' : ''}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _editHqDialog(hq),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              const Text(
                'Attendance, Tracking & Privacy Policy',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Card(
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      title: const Text('Default periodic shift tracking'),
                      subtitle: Text(
                        team.defaultPeriodicTracking
                            ? 'Enabled (${team.defaultPeriodicIntervalMin} min interval during shift only)'
                            : 'Off by default (Ping-on-demand only for minimal battery)',
                      ),
                      value: team.defaultPeriodicTracking,
                      onChanged: _saving
                          ? null
                          : (v) => _updateTeam(
                                team.copyWith(defaultPeriodicTracking: v),
                              ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Periodic tracking interval'),
                      trailing: DropdownButton<int>(
                        value: team.defaultPeriodicIntervalMin,
                        items: const [
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  _updateTeam(
                                    team.copyWith(
                                      defaultPeriodicIntervalMin: v,
                                    ),
                                  );
                                }
                              },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('HQ exit auto-checkout window'),
                      subtitle: const Text(
                        '0 min = "Left HQ" only; 30 min = check-out if exit is within 30 min of shift end',
                      ),
                      trailing: DropdownButton<int>(
                        value: team.hqExitCheckoutWindowMin,
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('Off (0m)')),
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                          DropdownMenuItem(value: 60, child: Text('60 min')),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  _updateTeam(
                                    team.copyWith(hqExitCheckoutWindowMin: v),
                                  );
                                }
                              },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Late check-in alert threshold'),
                      trailing: DropdownButton<int>(
                        value: team.lateThresholdMin,
                        items: const [
                          DropdownMenuItem(value: 10, child: Text('10 min')),
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  _updateTeam(
                                    team.copyWith(lateThresholdMin: v),
                                  );
                                }
                              },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Raw location retention'),
                      subtitle: const Text(
                        'Pruned automatically to protect privacy & Supabase Free storage',
                      ),
                      trailing: DropdownButton<int>(
                        value: team.locationRetentionDays,
                        items: const [
                          DropdownMenuItem(value: 30, child: Text('30 days')),
                          DropdownMenuItem(value: 60, child: Text('60 days')),
                          DropdownMenuItem(value: 90, child: Text('90 days')),
                          DropdownMenuItem(value: 180, child: Text('180 days')),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  _updateTeam(
                                    team.copyWith(locationRetentionDays: v),
                                  );
                                }
                              },
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      title: const Text('Allow optional visit address notes'),
                      subtitle: const Text(
                        'Turn off for strict area-only visits (patient privacy)',
                      ),
                      value: team.allowVisitAddressNotes,
                      onChanged: _saving
                          ? null
                          : (v) => _updateTeam(
                                team.copyWith(allowVisitAddressNotes: v),
                              ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
