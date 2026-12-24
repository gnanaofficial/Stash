import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons, Scaffold;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import '../../core/services/biometric_service.dart';
import '../../core/services/haptics.dart';
import '../../core/services/prefs.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/stash_art.dart';

/// Ask again after this long away. Shorter would interrupt quick app switches.
const lockAfter = Duration(minutes: 1);

bool shouldLock(DateTime? leftAt, DateTime now) =>
    leftAt != null && now.difference(leftAt) >= lockAfter;

/// Covers the whole app until the owner of the phone unlocks it. The account
/// stays signed in underneath, so a fingerprint is all it takes to get back.
class LockScreen extends ConsumerStatefulWidget {
  /// False while the splash is still in front.
  final bool ready;
  final VoidCallback onUnlocked;

  /// Null for guests, who have no password to fall back on.
  final String? email;
  final String? name;

  const LockScreen({
    super.key,
    required this.ready,
    required this.onUnlocked,
    this.email,
    this.name,
  });

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  bool _asked = false;
  bool _usePassword = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _askOnce();
  }

  @override
  void didUpdateWidget(LockScreen old) {
    super.didUpdateWidget(old);
    _askOnce();
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _askOnce() {
    if (!widget.ready || _asked) return;
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  void _done() {
    Haptics.success();
    widget.onUnlocked();
  }

  void _fail(String problem) {
    Haptics.error();
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<void> _scan() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final result =
        await ref.read(biometricProvider).unlock('Unlock your Stash vault');
    if (!mounted) return;
    switch (result) {
      case Unlock.ok:
        _done();
      case Unlock.notSetUp:
        // The phone's own lock was removed, which needs its PIN. Without it
        // there is nothing left to check, and the vault must stay reachable.
        await Prefs.set(Prefs.fingerprint, false);
        if (mounted) _done();
      case Unlock.lockedOut:
        _fail('Too many tries. Unlock your phone with its PIN, then try here.');
      case Unlock.cancelled:
        setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    if (_busy) return;
    if (_password.text.isEmpty) return _fail('Enter your password.');
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await SupabaseService.instance
          .signIn(email: widget.email!, password: _password.text);
      if (mounted) _done();
    } on AuthException catch (e) {
      if (mounted) _fail(authMessage(e));
    } catch (_) {
      if (mounted) _fail('Something went wrong. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    return Scaffold(
      backgroundColor: AppColors.lime,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(AppLayout.gutter),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (box.maxHeight > 480) ...[
                          const SizedBox(
                            height: 150,
                            child: FittedBox(child: StashArt()),
                          ),
                          const SizedBox(height: 36),
                        ],
                        Semantics(
                          header: true,
                          child: Text(
                            name == null ? 'Welcome back' : 'Hi, $name',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.title,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _usePassword
                              ? 'Password for ${widget.email}'
                              : 'Your vault is locked',
                          textAlign: TextAlign.center,
                          style: AppText.body.copyWith(
                              color: AppColors.ink.withValues(alpha: 0.75)),
                        ),
                        const SizedBox(height: 28),
                        if (_usePassword) ...[
                          AppField(
                            controller: _password,
                            placeholder: 'Password',
                            icon: CupertinoIcons.lock,
                            fill: AppColors.surface,
                            obscure: true,
                            autofocus: true,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _signIn(),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: AppButton(
                                label: 'Unlock',
                                loading: _busy,
                                onTap: _signIn),
                          ),
                        ] else
                          RoundIconButton(
                            icon: Icons.fingerprint,
                            label: 'Unlock with fingerprint',
                            size: 88,
                            background: AppColors.ink,
                            foreground: AppColors.lime,
                            onTap: _scan,
                          ),
                        if (_problem != null) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: AppColors.dangerSoft,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.control),
                              ),
                              child: Text(
                                _problem!,
                                textAlign: TextAlign.center,
                                style: AppText.label
                                    .copyWith(color: AppColors.danger),
                              ),
                            ),
                          ),
                        ],
                        if (widget.email != null) ...[
                          const SizedBox(height: 12),
                          Pressable(
                            radius: AppRadius.pill,
                            onTap: () => setState(() {
                              _usePassword = !_usePassword;
                              _problem = null;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                _usePassword
                                    ? 'Use fingerprint'
                                    : 'Use password instead',
                                style: AppText.bodyStrong,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns the lock on, once the phone confirms whose finger it is.
Future<bool> turnOnFingerprint(BiometricService phone) async {
  final ok =
      await phone.unlock('Confirm it is you to turn this on') == Unlock.ok;
  if (ok) {
    await Prefs.set(Prefs.fingerprint, true);
    Haptics.success();
  }
  return ok;
}

/// Offered once, right after signing in.
class FingerprintOffer extends ConsumerStatefulWidget {
  const FingerprintOffer({super.key});

  @override
  ConsumerState<FingerprintOffer> createState() => _FingerprintOfferState();
}

class _FingerprintOfferState extends ConsumerState<FingerprintOffer> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Unlock with your fingerprint?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'You stay signed in, and Stash opens with your fingerprint, face '
            'or phone PIN. No password to type, and nobody else can look '
            'inside your vault.',
            style: AppText.body.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Use fingerprint',
            icon: Icons.fingerprint,
            loading: _busy,
            onTap: () async {
              setState(() => _busy = true);
              final on = await turnOnFingerprint(ref.read(biometricProvider));
              if (!context.mounted) return;
              on ? Navigator.pop(context) : setState(() => _busy = false);
            },
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Not now',
            style: AppButtonStyle.soft,
            onTap: () {
              Prefs.set(Prefs.fingerprint, false);
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}
