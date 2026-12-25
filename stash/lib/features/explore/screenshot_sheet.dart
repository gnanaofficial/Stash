import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../../core/services/city_places.dart';
import '../../core/services/haptics.dart';
import '../../core/services/phone.dart';
import '../../core/services/reel_places.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import 'post_places_sheet.dart';

/// Lets the person choose a screenshot, then opens [ScreenshotSheet].
Future<void> pickScreenshot(BuildContext context) async {
  final picked = await FilePicker.platform.pickFiles(type: FileType.image);
  final path = picked?.files.single.path;
  if (path == null || !context.mounted) return;
  await showAppSheet<void>(context, (_) => ScreenshotSheet(File(path)));
}

/// Reads the names in a screenshot. They can be corrected before anything is
/// looked up, since fancy lettering is easily misread.
class ScreenshotSheet extends ConsumerStatefulWidget {
  final File picture;
  const ScreenshotSheet(this.picture, {super.key});

  @override
  ConsumerState<ScreenshotSheet> createState() => _ScreenshotSheetState();
}

class _ScreenshotSheetState extends ConsumerState<ScreenshotSheet> {
  final _names = TextEditingController();
  final _city = TextEditingController();
  bool _reading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _names.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final text = await ref.read(phoneProvider).readText(widget.picture);
      final found = namesInScreenshot(text);
      _names.text = found.names.join('\n');
      _city.text = found.city ?? _exploreCity;
      if (found.names.isEmpty) {
        _problem = 'I could not find any names in it. Type them here instead.';
      }
    } catch (_) {
      _city.text = _exploreCity;
      _problem = 'I could not read that picture. Type the names here instead.';
    }
    if (mounted) setState(() => _reading = false);
  }

  /// Most screenshots are about the city somebody is looking at already.
  String get _exploreCity {
    final city = Hive.box<dynamic>('app').get('exploreCity');
    return city is Map ? '${city['name'] ?? ''}' : '';
  }

  void _find() {
    final city = cityName(_city.text);
    final listed = [
      for (final line in _names.text.split('\n'))
        if (placeFromLine(line, city) case final place?) place,
    ];
    if (city.isEmpty || listed.isEmpty) {
      Haptics.error();
      setState(() => _problem = listed.isEmpty
          ? 'Write at least one name.'
          : 'Which city are they in?');
      return;
    }
    final navigator = Navigator.of(context)..pop();
    showAppSheet<void>(navigator.context,
        (_) => PostPlacesSheet(null, listed.take(20).toList()));
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Places in this picture',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: SizedBox(
              height: 150,
              child: Image.file(
                widget.picture,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                cacheWidth: 900,
                errorBuilder: (_, __, ___) =>
                    const ColoredBox(color: AppColors.sunken),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_reading)
            Row(
              children: [
                const CupertinoActivityIndicator(
                    radius: 9, color: AppColors.ink),
                const SizedBox(width: 10),
                Expanded(
                    child: Text('Reading the words', style: AppText.label)),
              ],
            )
          else ...[
            Text(
              _problem ?? 'Check the names, one on each line.',
              style: _problem == null
                  ? AppText.label
                  : AppText.bodyStrong.copyWith(color: AppColors.warning),
            ),
            const SizedBox(height: 10),
            AppField(
              controller: _names,
              placeholder: 'Cafe Bahar, Basheerbagh',
              fill: AppColors.canvas,
              maxLines: 6,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
            ),
            const SizedBox(height: 10),
            AppField(
              controller: _city,
              placeholder: 'City',
              icon: CupertinoIcons.location,
              fill: AppColors.canvas,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _find(),
            ),
            const SizedBox(height: 16),
            AppButton(
              label: 'Find them on the map',
              icon: CupertinoIcons.map_fill,
              onTap: _find,
            ),
          ],
        ],
      ),
    );
  }
}
