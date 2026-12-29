import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/demo/demo_work_tracker_repository.dart';
import '../../providers/app_providers.dart';
import '../setup/backend_setup_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await ref.read(authProvider.notifier).signIn(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
  }

  Future<void> _demoQuickLogin(String email) async {
    await ref.read(runtimeConfigProvider.notifier).setDemoMode(true);
    _emailController.text = email;
    _passwordController.text = DemoWorkTrackerRepository.demoPassword;
    await ref.read(authProvider.notifier).signIn(
          email: email,
          password: DemoWorkTrackerRepository.demoPassword,
        );
  }

  void _openBackendSetup() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BackendSetupScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final runtimeCfg = ref.watch(runtimeConfigProvider);
    final demoMode = !runtimeCfg.isLiveMode;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryTeal,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.location_on_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Work Tracker',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            Text(
                              'Shift attendance & field operations • Cairo & Giza',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.outlined(
                        key: const Key('login_backend_setup_icon'),
                        tooltip: 'Configure Backend (Supabase)',
                        onPressed: _openBackendSetup,
                        icon: const Icon(Icons.settings_input_component),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  if (auth.kickedByNewDevice)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.accentAmber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.accentAmber),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.devices_other, color: AppTheme.accentAmber),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Signed out because your account was accessed on a new device. Your Senior Manager was notified.',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (auth.error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.dangerRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.dangerRed),
                      ),
                      child: Text(
                        auth.error!,
                        style: const TextStyle(
                          color: AppTheme.dangerRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Sign in',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                ActionChip(
                                  key: const Key('login_mode_chip'),
                                  avatar: Icon(
                                    demoMode
                                        ? Icons.science_outlined
                                        : Icons.cloud_done_outlined,
                                    size: 16,
                                    color: demoMode
                                        ? AppTheme.accentAmber
                                        : AppTheme.successGreen,
                                  ),
                                  label: Text(
                                    demoMode ? 'Demo • Setup' : 'Supabase Live',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: demoMode
                                          ? AppTheme.accentAmber
                                          : AppTheme.successGreen,
                                    ),
                                  ),
                                  onPressed: _openBackendSetup,
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              key: const Key('login_email_field'),
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Work email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (v) =>
                                  (v == null || !v.contains('@'))
                                      ? 'Enter a valid work email'
                                      : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('login_password_field'),
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                              ),
                              validator: (v) => (v == null || v.length < 6)
                                  ? 'Enter your password'
                                  : null,
                            ),
                            const SizedBox(height: 20),
                            FilledButton(
                              key: const Key('login_submit_button'),
                              onPressed: auth.loading ? null : _submit,
                              child: auth.loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Sign In'),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              key: const Key('login_configure_backend_btn'),
                              onPressed: _openBackendSetup,
                              icon: const Icon(Icons.cloud_sync_outlined,
                                  size: 18),
                              label: Text(
                                demoMode
                                    ? 'Connect Your Supabase Project'
                                    : 'Edit Supabase Connection Settings',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (demoMode) ...[
                    Card(
                      color: const Color(0xFFF0FDFA),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Quick Demo Access (Cairo & Giza Pilot)',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryDark,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'No Supabase keys configured yet — explore both roles offline with seeded Maadi HQ (500 m) & field visits:',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF475569),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              key: const Key('demo_manager_button'),
                              onPressed: auth.loading
                                  ? null
                                  : () => _demoQuickLogin(
                                        DemoWorkTrackerRepository.managerEmail,
                                      ),
                              icon: const Icon(Icons.admin_panel_settings),
                              label: const Text('Enter as Senior Manager'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: const Key('demo_staff_button'),
                              onPressed: auth.loading
                                  ? null
                                  : () => _demoQuickLogin(
                                        DemoWorkTrackerRepository.staffEmail,
                                      ),
                              icon: const Icon(Icons.medical_services_outlined),
                              label: const Text(
                                'Enter as Field Staff (Ahmed — On Shift)',
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: const Key('demo_new_staff_button'),
                              onPressed: auth.loading
                                  ? null
                                  : () => _demoQuickLogin(
                                        DemoWorkTrackerRepository.newStaffEmail,
                                      ),
                              icon: const Icon(Icons.verified_user_outlined),
                              label: const Text(
                                'Enter as New Staff (Consent Flow)',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'Accounts are created by your Senior Manager. One active phone per account.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
