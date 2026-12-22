import 'package:flutter/cupertino.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'app_theme.dart';

/// Cards for each kind of saved item dropping into a dark folder.
class StashArt extends StatelessWidget {
  const StashArt({super.key});

  static const _cards = [
    (AppColors.sky, CupertinoIcons.link, 14.0, 34.0, -0.16),
    (AppColors.pink, CupertinoIcons.camera_fill, 178.0, 22.0, 0.14),
    (AppColors.amber, CupertinoIcons.doc_fill, 62.0, 6.0, -0.05),
    (AppColors.lilac, CupertinoIcons.play_arrow_solid, 122.0, 48.0, 0.06),
  ];

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: 300,
        height: 236,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 76,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF2C3224),
                  borderRadius: BorderRadius.circular(32),
                ),
              ),
            ),
            for (final (i, (tone, icon, left, top, angle)) in _cards.indexed)
              Positioned(
                left: left,
                top: top,
                child: _drop(
                  still,
                  i,
                  Transform.rotate(
                    angle: angle,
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
              ),
            Positioned(
              left: 0,
              right: 0,
              top: 146,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(32),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drop(bool still, int i, Widget child) => still
      ? child
      : child.animate(delay: (120 + i * 90).ms).fadeIn(duration: 200.ms).moveY(
          begin: -70, end: 0, duration: 620.ms, curve: Curves.easeOutBack);
}
