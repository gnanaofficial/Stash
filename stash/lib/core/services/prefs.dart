import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/collection.dart';
import '../models/resource.dart';

/// Choices made in Profile. They belong to this phone, not to the account.
class Prefs {
  static Box<dynamic> get _app => Hive.box<dynamic>('app');

  /// Show the form for a shared link instead of saving it straight away.
  static const askFirst = 'askBeforeSaving';

  /// Open links in the phone's own browser or app.
  static const openOutside = 'openOutside';

  /// Skip animations, whatever the phone's own setting is.
  static const lessMotion = 'lessMotion';

  /// Lock the app behind the phone's fingerprint, face or PIN.
  static const fingerprint = 'fingerprintLock';

  /// Buzz when near a saved place.
  static const nearbyAlerts = 'nearbyAlerts';

  /// Stored as "off", since shaking for a surprise is on by default.
  static const noShake = 'noShake';

  static bool isOn(String key) => _app.get(key) == true;
  static Future<void> set(String key, bool on) => _app.put(key, on);

  /// True until the person has chosen yes or no.
  static bool neverAsked(String key) => _app.get(key) == null;

  static final changes = _app.listenable(keys: [lessMotion]);
}

/// Everything saved as a table that Excel and Google Sheets can open.
String exportCsv(List<ResourceModel> items, List<CollectionModel> collections) {
  final names = {for (final c in collections) c.id: c.name};
  String cell(String text) {
    // Titles come from websites. A leading = or + would run as a formula.
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
    return '"${safe.replaceAll('"', '""')}"';
  }

  final rows = [
    ['Title', 'Link', 'Collections', 'Tags', 'Note', 'Place', 'Saved on'],
    for (final r in items)
      [
        r.title,
        r.url,
        r.collectionIds.map((id) => names[id]).nonNulls.join(', '),
        r.tags.join(', '),
        r.notes,
        r.locationName ?? '',
        r.createdAt.toIso8601String().substring(0, 10),
      ],
  ];
  return rows.map((row) => row.map(cell).join(',')).join('\r\n');
}

/// UTF-8 with the marker Excel needs to show Telugu and other scripts.
List<int> csvBytes(String csv) => [0xEF, 0xBB, 0xBF, ...utf8.encode(csv)];
