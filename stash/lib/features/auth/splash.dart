import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/stash_art.dart';

/// Continues Android's own splash, which shows the same empty box in the same
/// spot: the cards drop in, then it clears to show the app underneath.
class Splash extends StatefulWidget {
  final VoidCallback onDone;
  const Splash({super.key, required this.onDone});

  /// Must match the box drawn in res/drawable-xxxhdpi/splash_box.png.
  static const artWidth = 150.0;

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
  late final _name = _time.drive(
      CurveTween(curve: const Interval(0.25, 0.6, curve: Curves.easeOutCubic)));
  late final _leave = _time.drive(
      CurveTween(curve: const Interval(0.8, 1, curve: Curves.easeInCubic)));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDone());
    } else if (!_time.isAnimating) {
      _time.forward();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onDone, // nobody has to wait for it
      child: FadeTransition(
        opacity: ReverseAnimation(_leave),
        child: ColoredBox(
          color: AppColors.lime,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const SizedBox(
                width: Splash.artWidth,
                child: FittedBox(
                  child: StashArt(once: Duration(milliseconds: 1150)),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, 104),
                child: FadeTransition(
                  opacity: _name,
                  child: Text('Stash', style: AppText.title),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
