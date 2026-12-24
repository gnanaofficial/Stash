import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../services/haptics.dart';
import 'app_theme.dart';

/// Wraps something with a photo on it. Opening makes that photo grow into the
/// top of [page]; closing shrinks the page back into the photo.
class GrowTap extends StatefulWidget {
  final WidgetBuilder page;

  /// Corner radius of the photo.
  final double radius;

  /// Give the photo the key, and call open when tapped.
  final Widget Function(BuildContext context, Key photo, VoidCallback open)
      builder;

  const GrowTap({
    super.key,
    required this.page,
    required this.builder,
    this.radius = AppRadius.card,
  });

  @override
  State<GrowTap> createState() => _GrowTapState();
}

class _GrowTapState extends State<GrowTap> {
  final _photo = GlobalKey();

  /// Where the photo is now. Null once it has left the screen.
  Rect? _where() {
    final box = _photo.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  @override
  Widget build(BuildContext context) => widget.builder(
        context,
        _photo,
        () => Navigator.push(
          context,
          GrowRoute<void>(
              where: _where, radius: widget.radius, builder: widget.page),
        ),
      );
}

class GrowRoute<T> extends PageRoute<T> {
  GrowRoute({required this.where, required this.radius, required this.builder});

  /// Height of the photo at the top of the page.
  static const photoHeight = 440.0;

  final Rect? Function() where;
  final double radius;
  final WidgetBuilder builder;

  // The page underneath stays in view while this one grows or is dragged.
  @override
  bool get opaque => false;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 440);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      builder(context);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      _Grow(route: this, animation: animation, child: child);
}

class _Grow extends StatefulWidget {
  final GrowRoute<dynamic> route;
  final Animation<double> animation;
  final Widget child;
  const _Grow(
      {required this.route, required this.animation, required this.child});

  @override
  State<_Grow> createState() => _GrowState();
}

class _GrowState extends State<_Grow> with SingleTickerProviderStateMixin {
  /// Let go beyond this, or with a flick, and the page closes.
  static const _far = 110.0;
  static const _flick = 700.0;

  late final _open = CurvedAnimation(
    parent: widget.animation,
    curve: Curves.fastOutSlowIn,
    reverseCurve: Curves.fastOutSlowIn.flipped,
  );
  late final AnimationController _back = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 280))
    ..addListener(() => _drag.value =
        _letGoAt * (1 - Curves.easeOutCubic.transform(_back.value)));

  final _drag = ValueNotifier(Offset.zero);
  Offset _start = Offset.zero;
  Offset _letGoAt = Offset.zero;
  bool _atTop = true;
  bool _willClose = false;
  Rect? _photo;

  @override
  void initState() {
    super.initState();
    _photo = widget.route.where();
    // The list underneath may have changed while the page was open.
    widget.animation.addStatusListener(_measureAgain);
  }

  void _measureAgain(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _photo = widget.route.where();
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_measureAgain);
    _open.dispose();
    _back.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _dragStart(DragStartDetails d) {
    _back.stop();
    _start = d.globalPosition - _drag.value;
    _willClose = false;
  }

  void _dragUpdate(DragUpdateDetails d) {
    final moved = d.globalPosition - _start;
    _drag.value = Offset(moved.dx, moved.dy < 0 ? 0 : moved.dy);
    final far = _drag.value.dy > _far;
    if (far && !_willClose) Haptics.tick(); // letting go now closes it
    _willClose = far;
  }

  void _dragEnd(DragEndDetails d) {
    final speed = d.velocity.pixelsPerSecond.dy;
    final close = _drag.value.dy > 0 &&
        (speed > _flick || (_willClose && speed > -_flick));
    if (close && widget.route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      _letGoAt = _drag.value;
      _back.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final page = RepaintBoundary(
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0) _atTop = n.metrics.pixels <= 0;
          return false;
        },
        child: RawGestureDetector(
          gestures: {
            _PullDown: GestureRecognizerFactoryWithHandlers<_PullDown>(
              () => _PullDown(() => _atTop && widget.route.isCurrent),
              (pull) => pull
                ..onStart = _dragStart
                ..onUpdate = _dragUpdate
                ..onEnd = _dragEnd
                ..onCancel = () => _dragEnd(DragEndDetails()),
            ),
          },
          child: widget.child,
        ),
      ),
    );

    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      return AnimatedBuilder(
        animation: Listenable.merge([_open, _drag]),
        child: page,
        builder: (context, child) {
          final t = _open.value;
          final pull = _drag.value;
          final pulled = (pull.dy / (size.height * 0.6)).clamp(0.0, 1.0);
          final shrink = 1 - 0.24 * pulled;
          // Where the page is under the finger; the whole screen at rest.
          final held = Rect.fromLTWH(
            size.width * (1 - shrink) / 2 + pull.dx * 0.6,
            pull.dy * 0.8,
            size.width * shrink,
            size.height * shrink,
          );

          // Growing works when the photo has the same shape in both places.
          // If not, or when it has gone, the page simply fades.
          final photo = _photo;
          final grows = !still &&
              photo != null &&
              (GrowRoute.photoHeight * photo.width / size.width - photo.height)
                      .abs() <
                  40;
          final rect = grows ? Rect.lerp(photo, held, t)! : held;
          final closing = widget.animation.status == AnimationStatus.reverse;
          // The real photo sits right underneath, behind the menu. Blending
          // into it at the end is what makes it slide under the menu.
          final blend = grows ? (closing ? 0.3 : 0.1) : 1.0;
          final radius = Radius.circular(
              (grows ? (1 - t) * widget.route.radius : 0) +
                  t * AppRadius.panel * (pulled * 6).clamp(0.0, 1.0));

          return Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: AppColors.ink
                      .withValues(alpha: 0.45 * t * (1 - pulled * 0.8)),
                ),
              ),
              Positioned.fromRect(
                rect: rect,
                child: Opacity(
                  opacity: (t / blend).clamp(0.0, 1.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(radius),
                    // Laid out once at full size and only scaled, so nothing
                    // inside is measured again while it moves.
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: size.width,
                      maxWidth: size.width,
                      minHeight: size.height,
                      maxHeight: size.height,
                      child: Transform.scale(
                        alignment: Alignment.topLeft,
                        scale: rect.width / size.width,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    });
  }
}

/// A downward drag that starts at the top of the page. It claims the finger a
/// little before the scroll view would; every other drag still scrolls.
class _PullDown extends VerticalDragGestureRecognizer {
  final bool Function() allowed;
  _PullDown(this.allowed);

  @override
  bool hasSufficientGlobalDistanceToAccept(
          PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      allowed() && globalDistanceMoved > 9;
}
