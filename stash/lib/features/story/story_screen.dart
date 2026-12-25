import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/services/haptics.dart';
import '../../core/services/phone.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';
import 'story_painter.dart';

/// Plays a trip as a short film with the person's own photos, and shares it.
class StoryScreen extends ConsumerStatefulWidget {
  final TripStory story;
  const StoryScreen(this.story, {super.key});

  @override
  ConsumerState<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends ConsumerState<StoryScreen>
    with SingleTickerProviderStateMixin {
  static const _fps = 24;

  late final _play =
      AnimationController(vsync: this, duration: widget.story.length);
  late final _photos = List<ui.Image?>.filled(widget.story.stops.length, null);

  /// 0 to 1 while the video is made, else null.
  double? _making;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.value = 1;
    } else if (!_play.isAnimating && _making == null) {
      _play.repeat();
    }
  }

  @override
  void dispose() {
    _play.dispose();
    for (final p in _photos) {
      p?.dispose();
    }
    super.dispose();
  }

  Future<void> _addPhotos() async {
    final picked = await FilePicker.platform
        .pickFiles(type: FileType.image, allowMultiple: true);
    if (picked == null) return;
    final free = [
      for (var i = 0; i < _photos.length; i++)
        if (_photos[i] == null) i,
    ];
    // With every stop filled, new photos start over from the first.
    final places =
        free.isEmpty ? [for (var i = 0; i < _photos.length; i++) i] : free;
    for (final (n, file) in picked.files.take(places.length).indexed) {
      if (file.path == null) continue;
      try {
        final codec = await ui.instantiateImageCodec(
            await File(file.path!).readAsBytes(),
            targetWidth: 720);
        final photo = (await codec.getNextFrame()).image;
        codec.dispose();
        if (!mounted) {
          photo.dispose();
          return;
        }
        setState(() {
          _photos[places[n]]?.dispose();
          _photos[places[n]] = photo;
        });
      } catch (_) {
        showNotice('One of those photos could not be opened.');
      }
    }
  }

  Future<void> _share() async {
    final phone = ref.read(phoneProvider);
    final folder = Directory.systemTemp.path;
    _play.stop();
    setState(() => _making = 0);
    XFile? result;
    try {
      if (!phone.supported) throw UnsupportedError('video');
      final file = File('$folder/stash-trip.mp4');
      await phone.videoStart(file, 720, 1280, _fps);
      final frames = widget.story.length.inMilliseconds * _fps ~/ 1000;
      for (var i = 0; i < frames; i++) {
        final frame =
            await storyFrame(widget.story, _photos, i / (frames - 1), 2);
        final pixels = await frame.toByteData();
        frame.dispose();
        await phone.videoFrame(pixels!.buffer.asUint8List());
        if (!mounted) {
          await phone.videoCancel();
          return;
        }
        setState(() => _making = (i + 1) / frames);
      }
      await phone.videoEnd();
      result = XFile(file.path, mimeType: 'video/mp4');
    } catch (e) {
      debugPrint('[Story] $e');
      if (phone.supported) await phone.videoCancel().catchError((_) {});
      result = await _picture(folder);
      if (result != null) {
        showNotice(
            'This phone could not make the video, so here is a picture.');
      }
    }
    if (!mounted) return;
    setState(() => _making = null);
    didChangeDependencies(); // plays again
    if (result == null) {
      Haptics.error();
      showNotice('The story could not be made. Please try again.');
      return;
    }
    Haptics.success();
    await SharePlus.instance.share(ShareParams(files: [result]));
  }

  Future<XFile?> _picture(String folder) async {
    try {
      final frame = await storyFrame(widget.story, _photos, 1, 3);
      final png = await frame.toByteData(format: ui.ImageByteFormat.png);
      frame.dispose();
      final file = File('$folder/stash-trip.png');
      await file.writeAsBytes(png!.buffer.asUint8List());
      return XFile(file.path, mimeType: 'image/png');
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final making = _making;
    final filled = _photos.nonNulls.length;
    return PopScope(
      canPop: making == null,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageBar(title: 'Trip story'),
                const SizedBox(height: 14),
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        child: Semantics(
                          label:
                              '${widget.story.title}, a story with ${widget.story.stops.length} stops',
                          child: AnimatedBuilder(
                            animation: _play,
                            builder: (_, __) => CustomPaint(
                              size: Size.infinite,
                              painter: StoryPainter(
                                  widget.story, _photos, making ?? _play.value),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                AppButton(
                  label: making == null
                      ? 'Share the story'
                      : 'Making the video, ${(making * 100).round()}%',
                  icon: CupertinoIcons.share,
                  style: AppButtonStyle.lime,
                  onTap: making == null ? _share : null,
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: filled == 0
                      ? 'Add your photos'
                      : '$filled of ${_photos.length} photos added',
                  icon: CupertinoIcons.photo,
                  style: AppButtonStyle.soft,
                  onTap: making == null ? _addPhotos : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
