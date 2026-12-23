import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/services/biometric_service.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../home/home_screen.dart';
import '../../core/theme/stash_art.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  int _selectedSegment = 0; // 0 = Sign In, 1 = Sign Up
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _repeatController = TextEditingController();
  final _usernameController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;
  String? _notice;
  bool _canCheckBiometrics = false;

  bool get _isSignUp => _selectedSegment == 1;

  @override
  void initState() {
    super.initState();
    _checkBiometrics();
    // A confirmation link opened from the email signs in on its own.
    _changes = SupabaseService.instance.client?.auth.onAuthStateChange.listen(
      (change) {
        if (change.session != null) _enter();
      },
      onError: (Object _) => _show(
          error: 'That link has expired or was already used. Try signing in.'),
    );
  }

  Future<void> _checkBiometrics() async {
    final canCheck = await BiometricService.instance.canCheckBiometrics();
    if (mounted) setState(() => _canCheckBiometrics = canCheck);
  }

  Future<void> _unlockWithBiometrics() async {
    final authenticated = await BiometricService.instance.authenticate(
      reason: 'Scan fingerprint to unlock STASH Vault',
    );
    if (authenticated && mounted) {
      _goHome();
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _repeatController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final form = _buildForm(context);
    return Scaffold(
      backgroundColor: wide ? AppColors.canvas : AppColors.lime,
      body: wide
          ? Row(
              children: [
                const Expanded(
                  child: ColoredBox(
                    color: AppColors.lime,
                    child: SafeArea(
                      child:
                          Center(child: SizedBox(width: 460, child: _Intro())),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: SizedBox(width: 460, child: form),
                    ),
                  ),
                ),
              ],
            )
          : LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        Expanded(
                          child: SafeArea(
                            bottom: false,
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 520),
                                child: _Intro(compact: box.maxHeight < 760),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: double.infinity,
                          decoration: const BoxDecoration(
                            color: AppColors.canvas,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(AppRadius.panel),
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 520),
                                child: form,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final tone = _errorMessage != null ? AppColors.danger : AppColors.positive;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedSwitch(
              labels: const ['Sign in', 'Sign up'],
              selected: _selectedSegment,
              onChanged: (i) => setState(() {
                _selectedSegment = i;
                _errorMessage = null;
                _notice = null;
              }),
            ),
            const SizedBox(height: 16),
            if (_errorMessage ?? _notice case final message?) ...[
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _errorMessage != null
                        ? AppColors.dangerSoft
                        : AppColors.positiveSoft,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                  child: Row(
                    children: [
                      Icon(
                          _errorMessage != null
                              ? CupertinoIcons.exclamationmark_circle
                              : CupertinoIcons.mail,
                          color: tone,
                          size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          message,
                          style: AppText.label.copyWith(color: tone),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _isSignUp
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppField(
                        controller: _usernameController,
                        placeholder: 'Username',
                        icon: CupertinoIcons.person,
                        fill: AppColors.surface,
                        textInputAction: TextInputAction.next,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            AppField(
              controller: _emailController,
              placeholder: 'Email address',
              icon: CupertinoIcons.mail,
              fill: AppColors.surface,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            AppField(
              controller: _passwordController,
              placeholder: 'Password',
              icon: CupertinoIcons.lock,
              fill: AppColors.surface,
              obscure: true,
              autofillHints: [
                _isSignUp ? AutofillHints.newPassword : AutofillHints.password,
              ],
              textInputAction:
                  _isSignUp ? TextInputAction.next : TextInputAction.done,
              onSubmitted: (_) =>
                  _isLoading || _isSignUp ? null : _authenticate(),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _isSignUp
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AppField(
                        controller: _repeatController,
                        placeholder: 'Re-enter password',
                        icon: CupertinoIcons.lock_rotation,
                        fill: AppColors.surface,
                        obscure: true,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _isLoading ? null : _authenticate(),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: _isSignUp ? 'Create account' : 'Sign in',
                    loading: _isLoading,
                    onTap: _authenticate,
                  ),
                ),
                if (_canCheckBiometrics && !_isSignUp) ...[
                  const SizedBox(width: 8),
                  RoundIconButton(
                    icon: Icons.fingerprint,
                    label: 'Unlock with fingerprint',
                    size: 54,
                    onTap: _unlockWithBiometrics,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            if (!_isSignUp)
              _TextAction(label: 'Forgot password?', onTap: _forgot),
            Pressable(
              onTap: () {
                Hive.box<dynamic>('app').put('guest', true);
                _goHome();
              },
              radius: AppRadius.pill,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Continue offline',
                  textAlign: TextAlign.center,
                  style: AppText.bodyStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _entered = false;
  StreamSubscription<AuthState>? _changes;

  /// Clears everything underneath, so back never returns to this page.
  void _goHome() => Navigator.pushAndRemoveUntil(
        context,
        CupertinoPageRoute<void>(builder: (_) => const HomeScreen()),
        (_) => false,
      );

  void _enter() {
    if (_entered || !mounted) return;
    _entered = true;
    ref.read(syncProvider.notifier).sync();
    _goHome();
  }

  void _show({String? error, String? notice}) {
    if (!mounted) return;
    setState(() {
      _errorMessage = error;
      _notice = notice;
    });
  }

  /// Runs one request at a time and turns failures into plain words.
  Future<void> _run(Future<void> Function(SupabaseService cloud) work) async {
    if (_isLoading) return;
    final cloud = SupabaseService.instance;
    if (!cloud.isInitialized) {
      _show(
          error:
              'Accounts are not set up in this version yet. You can continue offline.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _notice = null;
    });
    try {
      await work(cloud);
    } on AuthException catch (e) {
      debugPrint('[Auth] ${e.code} ${e.statusCode} ${e.message}');
      if (e.code == 'user_already_exists' && mounted) {
        setState(() => _selectedSegment = 0);
      }
      _show(error: authMessage(e));
    } catch (e) {
      debugPrint('[Auth] $e');
      _show(error: 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

  Future<void> _authenticate() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (!_emailShape.hasMatch(email)) {
      _show(error: 'Enter your full email address.');
      return;
    }
    if (password.length < 6) {
      _show(
          error: _isSignUp
              ? 'Choose a password with at least 6 characters.'
              : 'Enter your password.');
      return;
    }
    if (_isSignUp && _repeatController.text != password) {
      _show(error: 'The two passwords are not the same.');
      return;
    }
    await _run((cloud) async {
      if (_isSignUp) {
        await cloud.signUp(
          email: email,
          password: password,
          username: _usernameController.text.trim(),
        );
      } else {
        await cloud.signIn(email: email, password: password);
      }
      TextInput.finishAutofillContext();
      _enter();
    });
  }

  Future<void> _forgot() async {
    final email = _emailController.text.trim();
    if (!_emailShape.hasMatch(email)) {
      _show(error: 'Type your email above first, then tap Forgot password.');
      return;
    }
    await _run((cloud) async {
      await cloud.sendPasswordReset(email);
      _show(
          notice:
              'If $email has an account, a reset link is on its way. Open it on this phone.');
    });
  }
}

class _TextAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _TextAction({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        radius: AppRadius.pill,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: AppColors.inkMuted),
          ),
        ),
      );
}

/// Wordmark, artwork and headline shown above (or beside) the form.
class _Intro extends StatelessWidget {
  /// Shrinks the artwork so the form stays in view on short screens.
  final bool compact;
  const _Intro({this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, compact ? 20 : 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Stash', style: AppText.title.copyWith(fontSize: 24)),
          Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 12 : 20),
            child: Center(
              child: SizedBox(
                height: compact ? 130 : 236,
                child: const FittedBox(child: StashArt()),
              ),
            ),
          ),
          Text('Save it once.\nFind it later.', style: AppText.display),
        ],
      ),
    );
  }
}
