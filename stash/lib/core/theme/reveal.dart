import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Plays one entrance each time a tab is opened. Everything on the tab shares
/// this single animation, so it stays light and moves as one.
class TabReveal extends StatefulWidget {
  final bool active;
  final Widget child;
  const TabReveal({super.key, required this.active, required this.child});

  /// The running entrance, or null on pages that are not tabs.
  static Animation<double>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RevealScope>()?.animation;

  @override
  State<TabReveal> createState() => _TabRevealState();
}

class _TabRevealState extends State<TabReveal>
    with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  void _play() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      _entrance.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.active && _entrance.value == 0) _play();
  }

  @override
  void didUpdateWidget(TabReveal old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _play();
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _RevealScope(animation: _entrance, child: widget.child);
}

class _RevealScope extends InheritedWidget {
  final Animation<double> animation;
  const _RevealScope({required this.animation, required super.child});

  @override
  bool updateShouldNotify(_RevealScope old) => false;
}

extension Entrance on Widget {
  /// Fades in while rising a little, later for a higher [index].
  ///
  /// On a tab it follows the tab's own entrance. Elsewhere, or when [replay]
  /// is given, it plays by itself, and again whenever [replay] changes.
  Widget entrance(BuildContext context, {int index = 0, Object? replay}) {
    if (MediaQuery.disableAnimationsOf(context)) return this;
    final tab = replay == null ? TabReveal.of(context) : null;
    if (tab != null) {
      final start = index.clamp(0, 8) * 0.06;
      final part = tab.drive(CurveTween(
        curve: Interval(start, start + 0.5, curve: Curves.easeOutCubic),
      ));
      return FadeTransition(
        opacity: part,
        child: AnimatedBuilder(
          animation: part,
          child: this,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, 22 * (1 - part.value)),
            child: child,
          ),
        ),
      );
    }
    // Items further down appear while scrolling, so they must not wait.
    return animate(
      key: replay == null ? null : ValueKey(replay),
      delay: (index > 8 ? 0 : index * 45).ms,
    )
        .fadeIn(duration: 280.ms, curve: Curves.easeOut)
        .moveY(begin: 18, end: 0, duration: 460.ms, curve: Curves.easeOutCubic);
  }

  /// Slides down from above the screen, like a blind being lowered.
  Widget dropDown(BuildContext context) {
    final tab = TabReveal.of(context);
    if (tab == null) return this;
    return SlideTransition(
      position: tab.drive(
        Tween(begin: const Offset(0, -1), end: Offset.zero).chain(
          CurveTween(
              curve: const Interval(0, 0.65, curve: Curves.easeOutQuart)),
        ),
      ),
      child: this,
    );
  }
}
