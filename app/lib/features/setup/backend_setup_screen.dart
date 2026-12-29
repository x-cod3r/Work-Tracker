import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_config.dart';
import '../../core/config/runtime_config_service.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_providers.dart';

/// In-app UX screen allowing managers/admins to enter Supabase project URL and
/// Anon/Publishable Key at runtime without rebuilding the APK.
class BackendSetupScreen extends ConsumerStatefulWidget {
  const BackendSetupScreen({super.key});

  @override
  ConsumerState<BackendSetupScreen> createState() => _BackendSetupScreenState();
}

class _BackendSetupScreenState extends ConsumerState<BackendSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlCtrl;
  late final TextEditingController _keyCtrl;

  bool _obscureKey = true;
  bool _testing = false;
  bool _saving = false;
  ConnectionTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(runtimeConfigProvider);
    _urlCtrl = TextEditingController(text: cfg.supabaseUrl);
    _keyCtrl = TextEditingController(text: cfg.supabaseAnonKey);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final res = await ref.read(runtimeConfigServiceProvider).testConnection(
          url: _urlCtrl.text,
          anonKey: _keyCtrl.text,
        );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
  }

  Future<void> _saveLiveConfig() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref.read(authProvider.notifier).signOut();
      await ref.read(runtimeConfigProvider.notifier).saveLiveSupabase(
            url: _urlCtrl.text,
            anonKey: _keyCtrl.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connected to Live Supabase! You can now sign in.'),
          backgroundColor: AppTheme.successGreen,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to initialize Supabase: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _switchToDemo() async {
    setState(() => _saving = true);
    try {
      await ref.read(authProvider.notifier).signOut();
      await ref.read(runtimeConfigProvider.notifier).setDemoMode(true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Switched to Offline Cairo & Giza Demo.')),
      );
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearCredentials() async {
    await ref.read(authProvider.notifier).signOut();
    await ref.read(runtimeConfigProvider.notifier).clearSavedConfig();
    _urlCtrl.clear();
    _keyCtrl.clear();
    if (!mounted) return;
    setState(() => _testResult = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved backend credentials cleared.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(runtimeConfigProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Backend & Connection Setup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Current status card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: (config.isLiveMode
                      ? AppTheme.successGreen
                      : AppTheme.accentAmber)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: config.isLiveMode
                    ? AppTheme.successGreen
                    : AppTheme.accentAmber,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  config.isLiveMode ? Icons.cloud_done : Icons.science_outlined,
                  color: config.isLiveMode
                      ? AppTheme.successGreen
                      : AppTheme.accentAmber,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        config.isLiveMode
                            ? 'Live Supabase Connected'
                            : 'Offline Demo Mode Active',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        config.isLiveMode
                            ? config.supabaseUrl
                            : 'Enter your Supabase Project URL and Anon/Publishable Key below to connect live.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Credentials Form
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Supabase Free Project Credentials',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Find these in Supabase Dashboard → Project Settings → API. Saved locally on this phone.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const Key('setup_supabase_url_field'),
                      controller: _urlCtrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Supabase Project URL',
                        hintText: 'https://your-project-ref.supabase.co',
                        prefixIcon: Icon(Icons.link),
                      ),
                      validator: (v) {
                        final val = (v ?? '').trim();
                        if (!val.startsWith('https://') ||
                            !val.contains('.')) {
                          return 'Enter a valid https:// Supabase URL';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('setup_supabase_key_field'),
                      controller: _keyCtrl,
                      obscureText: _obscureKey,
                      decoration: InputDecoration(
                        labelText: 'Supabase Anon / Publishable Key',
                        hintText: 'eyJhbGci... or sb_publishable_...',
                        prefixIcon: const Icon(Icons.vpn_key_outlined),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () =>
                              setState(() => _obscureKey = !_obscureKey),
                        ),
                      ),
                      validator: (v) {
                        if ((v ?? '').trim().length < 20) {
                          return 'Enter the full Supabase anon/publishable key';
                        }
                        return null;
                      },
                    ),
                    if (_testResult != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (_testResult!.ok
                                  ? AppTheme.successGreen
                                  : AppTheme.dangerRed)
                              .withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _testResult!.ok
                                  ? Icons.check_circle
                                  : Icons.error_outline,
                              color: _testResult!.ok
                                  ? AppTheme.successGreen
                                  : AppTheme.dangerRed,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _testResult!.message,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('setup_test_connection_btn'),
                            onPressed:
                                (_testing || _saving) ? null : _testConnection,
                            icon: _testing
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.wifi_find, size: 18),
                            label: const Text('Test'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            key: const Key('setup_save_connect_btn'),
                            onPressed:
                                (_testing || _saving) ? null : _saveLiveConfig,
                            icon: _saving
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined, size: 18),
                            label: const Text('Save & Connect'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (config.isLiveMode)
                          Expanded(
                            child: TextButton(
                              onPressed: _saving ? null : _switchToDemo,
                              child: const Text('Switch to Demo Mode'),
                            ),
                          ),
                        if (config.supabaseUrl.isNotEmpty)
                          Expanded(
                            child: TextButton(
                              onPressed: _saving ? null : _clearCredentials,
                              child: const Text('Clear Saved Keys'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),
          // Build-time Android capabilities status
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Native Android Build Capabilities',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Android requires Google Maps and Firebase config files at APK build time. You can still configure HQ coordinates, 500 m geofence, shifts, visits, and live Supabase sync right inside this app.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 10),
                  _CapabilityRow(
                    title: 'Google Maps SDK Key',
                    enabled: AppConfig.isGoogleMapsConfigured,
                    enabledText: 'Bundled in APK',
                    disabledText:
                        'Using coordinate overview (set GOOGLE_MAPS_API_KEY secret in GitHub to enable tiles)',
                  ),
                  const Divider(height: 16),
                  const _CapabilityRow(
                    title: 'HQ 500 m Geofence, Shifts & Team Policies',
                    enabled: true,
                    enabledText:
                        'Editable in Manager → More → HQ Geofence & Team Settings',
                    disabledText: '',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({
    required this.title,
    required this.enabled,
    required this.enabledText,
    required this.disabledText,
  });

  final String title;
  final bool enabled;
  final String enabledText;
  final String disabledText;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          enabled ? Icons.check_circle : Icons.info_outline,
          size: 18,
          color: enabled ? AppTheme.successGreen : AppTheme.infoBlue,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              Text(
                enabled ? enabledText : disabledText,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
