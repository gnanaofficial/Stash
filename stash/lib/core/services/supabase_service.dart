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

/// Links that belong to the app itself.
const authLinkPrefix = 'com.stash.stash://';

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

  /// The chosen username, else the start of the email. Null for guests.
  String? get displayName {
    final user = currentUser;
    if (user == null) return null;
    final chosen = '${user.userMetadata?['username'] ?? ''}'.trim();
    return chosen.isNotEmpty ? chosen : (user.email ?? '').split('@').first;
  }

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

  /// Emailed links open the app here. Must also be listed in Supabase under
  /// Authentication > URL Configuration > Redirect URLs.
  static const _returnTo = '${authLinkPrefix}login-callback';

  /// Creates the account and signs in to it.
  Future<void> signUp({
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
    // Supabase does not say outright that an address is taken; it answers
    // with a user that has no way to sign in.
    if (response.session == null &&
        (response.user?.identities?.isEmpty ?? false)) {
      throw const AuthException('Already registered',
          code: 'user_already_exists');
    }
    if (response.session == null) {
      await signIn(email: email, password: password);
    }
  }

  Future<void> sendPasswordReset(String email) =>
      client!.auth.resetPasswordForEmail(email, redirectTo: _returnTo);

  Future<void> setPassword(String password) =>
      client!.auth.updateUser(UserAttributes(password: password));

  Future<void> setName(String name) =>
      client!.auth.updateUser(UserAttributes(data: {'username': name}));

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

/// What to tell the user when signing up or in fails.
String authMessage(AuthException e) {
  if (e is AuthRetryableFetchException) {
    return 'Could not reach the server. Check your internet and try again.';
  }
  final text = e.message.toLowerCase();
  return switch (e.code) {
    'user_already_exists' ||
    'email_exists' =>
      'That email already has an account. Sign in instead.',
    'invalid_credentials' => 'Wrong email or password.',
    'email_not_confirmed' =>
      'Your account is made, but signing in is not open yet. Try again later.',
    'weak_password' => 'Use a longer password with letters and numbers.',
    'same_password' => 'That is already your password. Choose a new one.',
    'email_address_invalid' ||
    'validation_failed' =>
      'That email address does not look right.',
    'email_address_not_authorized' =>
      'Stash cannot send email to that address yet. Please contact support.',
    'over_email_send_rate_limit' =>
      'Too many emails were sent just now. Try again in an hour.',
    'over_request_rate_limit' => 'Too many tries. Wait a few minutes.',
    'signup_disabled' => 'New accounts are closed right now.',
    _ when text.contains('sending') && text.contains('email') =>
      'The confirmation email could not be sent. Please try again later.',
    _ => e.message,
  };
}
