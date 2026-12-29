import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';

class RuntimeBackendConfig {
  const RuntimeBackendConfig({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.useDemoMode,
  });

  final String supabaseUrl;
  final String supabaseAnonKey;
  final bool useDemoMode;

  bool get hasValidSupabaseCredentials =>
      supabaseUrl.trim().startsWith('https://') &&
      supabaseAnonKey.trim().length >= 20;

  bool get isLiveMode => !useDemoMode && hasValidSupabaseCredentials;

  RuntimeBackendConfig copyWith({
    String? supabaseUrl,
    String? supabaseAnonKey,
    bool? useDemoMode,
  }) =>
      RuntimeBackendConfig(
        supabaseUrl: supabaseUrl ?? this.supabaseUrl,
        supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
        useDemoMode: useDemoMode ?? this.useDemoMode,
      );
}

class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

/// Loads, validates, tests, and persists Supabase connection settings entered
/// from the app UX so a single APK can connect to any Supabase project at runtime.
class RuntimeConfigService {
  const RuntimeConfigService();

  static const _keyUrl = 'wt_runtime_supabase_url';
  static const _keyAnon = 'wt_runtime_supabase_anon_key';
  static const _keyDemo = 'wt_runtime_use_demo_mode';

  Future<RuntimeBackendConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_keyUrl);
    final savedKey = prefs.getString(_keyAnon);
    final savedDemo = prefs.getBool(_keyDemo);

    final url = (savedUrl != null && savedUrl.trim().isNotEmpty)
        ? savedUrl.trim()
        : AppConfig.supabaseUrl.trim();
    final key = (savedKey != null && savedKey.trim().isNotEmpty)
        ? savedKey.trim()
        : AppConfig.supabaseAnonKey.trim();

    final hasCreds = url.startsWith('https://') && key.length >= 20;
    final useDemo = savedDemo ?? (!hasCreds || AppConfig.forceDemoMode);

    return RuntimeBackendConfig(
      supabaseUrl: url,
      supabaseAnonKey: key,
      useDemoMode: hasCreds ? useDemo : true,
    );
  }

  Future<void> save(RuntimeBackendConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUrl, config.supabaseUrl.trim());
    await prefs.setString(_keyAnon, config.supabaseAnonKey.trim());
    await prefs.setBool(_keyDemo, config.useDemoMode);
  }

  Future<void> clearSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUrl);
    await prefs.remove(_keyAnon);
    await prefs.setBool(_keyDemo, true);
  }

  /// Initializes or re-initializes the global Supabase client at runtime.
  Future<void> ensureSupabaseInitialized(RuntimeBackendConfig config) async {
    if (!config.isLiveMode) return;
    if (Supabase.instance.isInitialized) {
      await Supabase.instance.dispose();
    }
    await Supabase.initialize(
      url: config.supabaseUrl.trim(),
      publishableKey: config.supabaseAnonKey.trim(),
    );
  }

  /// Verifies reachability & API key against `<url>/rest/v1/` before saving.
  Future<ConnectionTestResult> testConnection({
    required String url,
    required String anonKey,
  }) async {
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanKey = anonKey.trim();

    if (!cleanUrl.startsWith('https://')) {
      return const ConnectionTestResult(
        ok: false,
        message: 'Supabase URL must start with https://',
      );
    }
    if (cleanKey.length < 20) {
      return const ConnectionTestResult(
        ok: false,
        message: 'Supabase Anon / Publishable key looks too short.',
      );
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$cleanUrl/rest/v1/');
      final req = await client.getUrl(uri);
      req.headers.set('apikey', cleanKey);
      req.headers.set('Authorization', 'Bearer $cleanKey');
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return const ConnectionTestResult(
          ok: true,
          message: 'Connected to Supabase successfully!',
        );
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return ConnectionTestResult(
          ok: false,
          message:
              'Server reachable, but API key was rejected (HTTP ${res.statusCode}).',
        );
      }
      return ConnectionTestResult(
        ok: false,
        message: 'Unexpected response from Supabase (HTTP ${res.statusCode}).',
      );
    } catch (e) {
      return ConnectionTestResult(
        ok: false,
        message: 'Could not reach Supabase: $e',
      );
    } finally {
      client.close(force: true);
    }
  }
}
