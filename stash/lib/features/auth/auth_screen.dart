import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
      Navigator.pushReplacement(
        context,
        CupertinoPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedSwitch(
            labels: const ['Sign in', 'Sign up'],
            selected: _selectedSegment,
            onChanged: (i) => setState(() {
              _selectedSegment = i;
              _errorMessage = null;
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
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 10),
          AppField(
            controller: _passwordController,
            placeholder: 'Password',
            icon: CupertinoIcons.lock,
            fill: AppColors.surface,
            obscure: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _isLoading ? null : _authenticate(),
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
          Pressable(
            onTap: () => Navigator.pushReplacement(
              context,
              CupertinoPageRoute(builder: (_) => const HomeScreen()),
            ),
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
    );
  }

  Future<void> _authenticate() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please enter both email and password.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _notice = null;
    });

    try {
      final cloud = SupabaseService.instance;
      if (!cloud.isInitialized) {
        setState(() => _errorMessage =
            'Accounts are not set up in this version yet. You can continue offline.');
        return;
      }
      if (_isSignUp) {
        final signedIn = await cloud.signUp(
          email: email,
          password: password,
          username: _usernameController.text.trim(),
        );
        if (!mounted) return;
        if (!signedIn) {
          setState(() {
            _selectedSegment = 0;
            _notice = 'We sent a link to $email. Open it, then sign in here.';
          });
          return;
        }
      } else {
        await cloud.signIn(email: email, password: password);
        if (!mounted) return;
      }
      ref.read(syncProvider.notifier).sync();
      Navigator.pushReplacement(
        context,
        CupertinoPageRoute(builder: (_) => const HomeScreen()),
      );
    } on AuthRetryableFetchException {
      setState(() => _errorMessage =
          'Could not reach the server. Check your internet and try again.');
    } on AuthException catch (e) {
      setState(() => _errorMessage = e.message);
    } catch (e) {
      debugPrint('[Auth] $e');
      setState(() => _errorMessage = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}

/// Wordmark, artwork and headline shown above (or beside) the form.
class _Intro extends StatelessWidget {
  /// Shrinks the artwork so the form stays in view on short screens.
  final bool compact;
  const _Intro({this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 16, 24, compact ? 20 : 28),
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
