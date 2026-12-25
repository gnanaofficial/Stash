import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final phoneProvider = Provider((_) => Phone());

/// Small things only Android can do; see PhoneBridge.kt.
class Phone {
  static const _phone = MethodChannel('stash/phone');
  static const _shake = EventChannel('stash/shake');

  bool get supported => Platform.isAndroid;

  /// The words in a picture, read on the phone and sent nowhere.
  Future<String> readText(File picture) async {
    final lines = await _phone.invokeListMethod<Map<dynamic, dynamic>>(
        'readText', picture.path);
    return inReadingOrder([
      for (final l in lines ?? const <Map<dynamic, dynamic>>[])
        (
          text: l['text'] as String,
          left: l['left'] as int,
          top: l['top'] as int,
          bottom: l['bottom'] as int,
        ),
    ]);
  }

  /// Fires for each shake while somebody listens.
  Stream<void> get shakes =>
      supported ? _shake.receiveBroadcastStream() : const Stream.empty();

  Future<void> keepAwake(bool on) async {
    if (supported) await _phone.invokeMethod<void>('keepAwake', on);
  }

  Future<void> ding() async {
    if (supported) await _phone.invokeMethod<void>('ding');
  }

  Future<void> videoStart(File to, int width, int height, int fps) =>
      _phone.invokeMethod<void>('videoStart',
          {'path': to.path, 'width': width, 'height': height, 'fps': fps});
  Future<void> videoFrame(Uint8List pixels) =>
      _phone.invokeMethod<void>('videoFrame', pixels);
  Future<void> videoEnd() => _phone.invokeMethod<void>('videoEnd');
  Future<void> videoCancel() => _phone.invokeMethod<void>('videoCancel');
}

/// The reader finds lines in any order, and splits "1." from the name beside
/// it. Puts them back as a person would read them.
String inReadingOrder(
    List<({String text, int left, int top, int bottom})> lines) {
  final rows = <List<({String text, int left, int top, int bottom})>>[];
  for (final line in [...lines]..sort((a, b) => a.top.compareTo(b.top))) {
    final row = rows.lastOrNull;
    final middle = (line.top + line.bottom) / 2;
    row != null && middle < row.first.bottom && middle > row.first.top
        ? row.add(line)
        : rows.add([line]);
  }
  return [
    for (final row in rows)
      (row..sort((a, b) => a.left.compareTo(b.left)))
          .map((l) => l.text)
          .join(' '),
  ].join('\n');
}
