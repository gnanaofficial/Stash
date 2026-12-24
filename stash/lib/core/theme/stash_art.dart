import 'package:flutter/cupertino.dart';
import '../services/haptics.dart';
import 'app_theme.dart';

/// Cards for each kind of saved item fall into a dark box, rest, sink inside,
/// and fall again. Holds still when the phone asks for less motion.
class StashArt extends StatefulWidget {
  /// Set to let the cards fall a single time, within this long, and stay.
  final Duration? once;
  const StashArt({super.key, this.once});

  @override
  State<StashArt> createState() => _StashArtState();
}

class _StashArtState extends State<StashArt>
    with SingleTickerProviderStateMixin {
  static const _cards = [
    (AppColors.sky, CupertinoIcons.link, 14.0, 34.0, -0.16),
    (AppColors.pink, CupertinoIcons.camera_fill, 178.0, 22.0, 0.14),
    (AppColors.amber, CupertinoIcons.doc_fill, 62.0, 6.0, -0.05),
    (AppColors.lilac, CupertinoIcons.play_arrow_solid, 122.0, 48.0, 0.06),
  ];

  // Parts of one round, as fractions of it.
  static const _fall = 0.13;
  static const _between = 0.065;
  static const _sinkFrom = 0.84;
  static const _sinkTo = 0.95;

  late final _round = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6500),
  );

  static double _landing(int i) => 0.02 + i * _between + _fall / 2.75;
  int _landed = 0;

  /// A tick for each card, only when they fall a single time.
  void _feelLandings() {
    if (_landed < _cards.length && _round.value >= _landing(_landed)) {
      _landed++;
      Haptics.tick();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.once != null) _round.addListener(_feelLandings);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _round
        ..stop()
        ..value = 0.7; // every card at rest in the box
    } else if (!_round.isAnimating) {
      final once = widget.once;
      once == null ? _round.repeat() : _round.animateTo(0.36, duration: once);
    }
  }

  @override
  void dispose() {
    _round.dispose();
    super.dispose();
  }

  static double _part(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: 300,
          height: 236,
          child: AnimatedBuilder(
            animation: _round,
            builder: (_, __) => _frame(_round.value),
          ),
        ),
      ),
    );
  }

  Widget _frame(double t) {
    // The box dips a little each time a card lands.
    var dip = 0.0;
    for (var i = 0; i < _cards.length; i++) {
      final landed = _landing(i);
      final since = _part(t, landed, landed + 0.05);
      if (since > 0 && since < 1) dip += 7 * (1 - since);
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _side(top: 76 + dip, color: const Color(0xFF2C3224)),
        Positioned.fill(
          child: ClipRect(
            clipper: const _AboveBoxFloor(),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (i, card) in _cards.indexed) _card(t, i, card, dip),
              ],
            ),
          ),
        ),
        _side(top: 146 + dip, color: AppColors.ink),
      ],
    );
  }

  Widget _side({required double top, required Color color}) => Positioned(
        left: 0,
        right: 0,
        top: top,
        bottom: 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(32),
          ),
        ),
      );

  Widget _card(double t, int i, (Color, IconData, double, double, double) card,
      double dip) {
    final (tone, icon, left, top, angle) = card;
    final start = 0.02 + i * _between;
    final fall = _part(t, start, start + _fall);
    final sink = Curves.easeInCubic.transform(_part(t, _sinkFrom, _sinkTo));
    final height = (1 - Curves.bounceOut.transform(fall)) * -300;
    return Positioned(
      left: left,
      top: top + height + sink * 175 + (fall == 1 ? dip : 0),
      child: Opacity(
        opacity: _part(fall, 0, 0.12),
        child: Transform.rotate(
          // Tumbles while falling and settles at its own tilt.
          angle: angle + (1 - fall) * (i.isEven ? -0.7 : 0.7),
          child: Container(
            width: 108,
            height: 136,
            padding: const EdgeInsets.all(14),
            alignment: Alignment.topLeft,
            decoration: BoxDecoration(
              color: tone,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(icon, size: 26, color: AppColors.ink),
          ),
        ),
      ),
    );
  }
}

/// Lets cards come from far above but never show below the box.
class _AboveBoxFloor extends CustomClipper<Rect> {
  const _AboveBoxFloor();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-80, -800, size.width + 80, 200);

  @override
  bool shouldReclip(_AboveBoxFloor old) => false;
}
