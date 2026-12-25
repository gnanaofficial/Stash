import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../core/theme/app_theme.dart';

class StoryStop {
  final String name;
  final LatLng at;
  const StoryStop(this.name, this.at);
}

class TripStory {
  final String title;
  final List<StoryStop> stops;
  const TripStory(this.title, this.stops);

  /// Starts at the first stop and always goes on to the nearest one left.
  factory TripStory.nearest(String title, List<StoryStop> all) {
    final left = [...all];
    final order = <StoryStop>[];
    while (left.isNotEmpty && order.length < 8) {
      if (order.isNotEmpty) {
        final from = order.last.at;
        left.sort((a, b) => const Distance()(from, a.at)
            .compareTo(const Distance()(from, b.at)));
      }
      order.add(left.removeAt(0));
    }
    return TripStory(title, order);
  }

  double get km {
    var metres = 0.0;
    for (var i = 1; i < stops.length; i++) {
      metres += const Distance()(stops[i - 1].at, stops[i].at);
    }
    return metres / 1000;
  }

  static const _intro = 1.0;
  static const _each = 1.5;
  static const _outro = 2.0;

  Duration get length => Duration(
      milliseconds: ((_intro + _each * stops.length + _outro) * 1000).round());
}

/// One moment of the story, drawn the same for the screen and the video.
class StoryPainter extends CustomPainter {
  /// Everything is placed for this size and scaled from there.
  static const page = Size(360, 640);

  final TripStory story;
  final List<ui.Image?> photos;

  /// 0 to 1 over the whole story.
  final double t;

  StoryPainter(this.story, this.photos, this.t);

  static const _map = Rect.fromLTRB(44, 176, 316, 392);
  static const _card = Rect.fromLTRB(24, 424, 336, 572);

  /// From 0 to 1 while [t] goes from [a] to [b].
  static double _part(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  List<Offset> _points() {
    // The same flattening as web maps, so it looks familiar.
    final flat = [
      for (final s in story.stops)
        Offset(
          s.at.longitudeInRad,
          -log(tan(pi / 4 + s.at.latitudeInRad / 2)),
        ),
    ];
    final xs = flat.map((p) => p.dx), ys = flat.map((p) => p.dy);
    final left = xs.reduce(min), top = ys.reduce(min);
    final wide = max(xs.reduce(max) - left, 1e-6);
    final high = max(ys.reduce(max) - top, 1e-6);
    final scale = min(_map.width / wide, _map.height / high);
    final shift = Offset(
      _map.left + (_map.width - (xs.reduce(max) - left) * scale) / 2,
      _map.top + (_map.height - (ys.reduce(max) - top) * scale) / 2,
    );
    return [
      for (final p in flat) shift + Offset(p.dx - left, p.dy - top) * scale,
    ];
  }

  void _text(Canvas canvas, String text, TextStyle style, Offset at,
      {double width = 312,
      int lines = 2,
      double opacity = 1,
      bool up = false}) {
    if (opacity <= 0) return;
    final painter = TextPainter(
      text: TextSpan(
          text: text,
          style:
              style.copyWith(color: style.color!.withValues(alpha: opacity))),
      textDirection: TextDirection.ltr,
      maxLines: lines,
      ellipsis: '\u2026',
    )..layout(maxWidth: width);
    painter.paint(canvas, up ? at - Offset(0, painter.height) : at);
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / page.width, size.height / page.height)
      ..clipRect(Offset.zero & page)
      ..drawColor(AppColors.ink, BlendMode.src);
    final dot = Paint()..color = const Color(0x1FFFFFFF);
    for (var y = 12.0; y < page.height; y += 24) {
      for (var x = 12.0; x < page.width; x += 24) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }

    final n = story.stops.length;
    final now = t * story.length.inMilliseconds / 1000;
    final at = (now - TripStory._intro) / TripStory._each; // in stops
    final ending = _part(now, TripStory._intro + TripStory._each * n,
        TripStory._intro + TripStory._each * n + 0.6);

    final start = Curves.easeOutCubic.transform(_part(now, 0, 0.7));
    _text(
      canvas,
      story.title,
      AppText.display.copyWith(color: AppColors.lime, fontSize: 36),
      Offset(24, 48 + 24 * (1 - start)),
      opacity: start,
    );

    if (n > 0) _route(canvas, at, n);
    for (var i = 0; i < n; i++) {
      final show = _part(at, i + 0.25, i + 0.5) *
          (1 - (i == n - 1 ? ending : _part(at, i + 1.1, i + 1.3)));
      if (show > 0) _stopCard(canvas, i, Curves.easeOut.transform(show));
    }
    if (ending > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(_card, const Radius.circular(28)),
        Paint()..color = AppColors.lime.withValues(alpha: ending),
      );
      _text(
        canvas,
        n == 1 ? '1 place' : '$n places',
        AppText.display.copyWith(color: AppColors.ink, fontSize: 40),
        const Offset(48, 450),
        width: 264,
        lines: 1,
        opacity: ending,
      );
      _text(
        canvas,
        story.km < 1
            ? 'All within a short walk'
            : '${story.km.round()} km of route',
        AppText.heading.copyWith(color: AppColors.ink),
        const Offset(48, 508),
        width: 264,
        lines: 1,
        opacity: ending,
      );
    }
    _text(
      canvas,
      'Made with Stash',
      AppText.label.copyWith(color: const Color(0xFFFFFFFF)),
      const Offset(24, 600),
      opacity: 0.7 * start,
    );
    canvas.restore();
  }

  void _route(Canvas canvas, double at, int n) {
    final points = _points();
    final line = Paint()
      ..color = AppColors.lime
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < n; i++) {
      final drawn = Curves.easeInOut.transform(_part(at, i - 0.15, i + 0.35));
      if (drawn == 0) break;
      canvas.drawLine(
          points[i - 1], Offset.lerp(points[i - 1], points[i], drawn)!, line);
    }
    for (var i = 0; i < n; i++) {
      final grown = _part(at, i + 0.25, i + 0.6);
      if (grown == 0) break;
      final r = 14 * Curves.easeOutBack.transform(grown);
      canvas
        ..drawCircle(points[i], r + 3, Paint()..color = AppColors.ink)
        ..drawCircle(points[i], r, Paint()..color = AppColors.lime);
      final number = TextPainter(
        text: TextSpan(
            text: '${i + 1}',
            style: AppText.bodyStrong.copyWith(
                fontSize: 14, color: AppColors.ink.withValues(alpha: grown))),
        textDirection: TextDirection.ltr,
      )..layout();
      number
        ..paint(canvas, points[i] - Offset(number.width / 2, number.height / 2))
        ..dispose();
    }
  }

  void _stopCard(Canvas canvas, int i, double show) {
    final photo = i < photos.length ? photos[i] : null;
    canvas
      ..save()
      ..translate(0, 22 * (1 - show))
      ..clipRRect(RRect.fromRectAndRadius(_card, const Radius.circular(28)));
    if (photo == null) {
      canvas.drawRect(
          _card, Paint()..color = AppColors.tone(i).withValues(alpha: show));
    } else {
      final whole = Size(photo.width.toDouble(), photo.height.toDouble());
      final cut = applyBoxFit(BoxFit.cover, whole, _card.size).source;
      canvas
        ..drawImageRect(
          photo,
          Alignment.center.inscribe(cut, Offset.zero & whole),
          _card,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, show),
        )
        ..drawRect(
          _card,
          Paint()
            ..shader = ui.Gradient.linear(_card.topCenter, _card.bottomCenter, [
              const Color(0x00000000),
              const Color(0xCC000000).withValues(alpha: 0.8 * show),
            ], [
              0.3,
              1
            ]),
        );
    }
    _text(
      canvas,
      story.stops[i].name,
      AppText.title.copyWith(
        fontSize: 26,
        color: photo == null ? AppColors.ink : const Color(0xFFFFFFFF),
      ),
      _card.bottomLeft + const Offset(22, -20),
      width: _card.width - 44,
      opacity: show,
      up: true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(StoryPainter old) => true;
}

/// Draws one moment as a picture, [scale] times the page size.
Future<ui.Image> storyFrame(
    TripStory story, List<ui.Image?> photos, double t, int scale) async {
  final recorder = ui.PictureRecorder();
  final size = StoryPainter.page * scale.toDouble();
  StoryPainter(story, photos, t).paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(size.width.round(), size.height.round());
  } finally {
    picture.dispose();
  }
}
