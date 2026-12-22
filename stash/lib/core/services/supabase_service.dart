import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// True for keys that open the whole database. They must never be in an app,
/// because anyone can pull them out of it.
bool isSecretKey(String key) {
  if (key.startsWith('sb_secret_')) return true;
  final parts = key.split('.');
  if (parts.length != 3) return false;
  try {
    final claims =
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
            as Map;
    return claims['role'] == 'service_role';
  } catch (_) {
    return false;
  }
}

class AssistantUnavailable implements Exception {
  /// Short code from the server, such as `ai_busy` or `daily_limit`.
  final String code;
  const AssistantUnavailable(this.code);
}

class SupabaseService {
  static final SupabaseService instance = SupabaseService._();
  SupabaseService._();

  // Filled in from env.json: flutter run --dart-define-from-file=env.json
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  SupabaseClient? get client =>
      _isInitialized ? Supabase.instance.client : null;
  User? get currentUser => client?.auth.currentUser;
  bool get isAuthenticated => currentUser != null;

  Future<void> initialize() async {
    if (_url.isEmpty || _key.isEmpty) {
      debugPrint('[Supabase] No keys in this build, working offline only.');
      return;
    }
    if (isSecretKey(_key)) {
      debugPrint('[Supabase] REFUSED: env.json holds a secret key. '
          'Use the publishable key instead.');
      return;
    }
    try {
      await Supabase.initialize(url: _url, publishableKey: _key);
      _isInitialized = true;
    } catch (e) {
      debugPrint('[Supabase] Could not start: $e');
    }
  }

  /// True when signed in, false when the email has to be confirmed first.
  Future<bool> signUp({
    required String email,
    required String password,
    String? username,
  }) async {
    final response = await client!.auth.signUp(
      email: email,
      password: password,
      data: {
        'username': username == null || username.isEmpty
            ? email.split('@')[0]
            : username
      },
    );
    return response.session != null;
  }

  Future<void> signIn({required String email, required String password}) async {
    await client!.auth.signInWithPassword(email: email, password: password);
  }

  Future<void> signOut() async {
    // Only this device; other phones stay signed in.
    await client?.auth.signOut(scope: SignOutScope.local);
  }

  /// Sends the conversation to the assistant function on the server.
  Future<Map<String, dynamic>> askAssistant(
      List<Map<String, String>> messages) async {
    try {
      final response = await client!.functions.invoke('assistant',
          body: {'messages': messages}).timeout(const Duration(seconds: 40));
      return (response.data as Map).cast<String, dynamic>();
    } on FunctionException catch (e) {
      final details = e.details;
      throw AssistantUnavailable(details is Map && details['error'] is String
          ? details['error'] as String
          : 'server_error');
    } catch (_) {
      throw const AssistantUnavailable('no_connection');
    }
  }
}
