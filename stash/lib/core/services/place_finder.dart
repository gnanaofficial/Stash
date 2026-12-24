import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';

class FoundPlace {
  final String name;
  final double latitude;
  final double longitude;
  const FoundPlace(this.name, this.latitude, this.longitude);
}

/// Turns a written place into coordinates, or null when it is not one.
typedef Geocoder = Future<(double, double)?> Function(String place);

final geocoderProvider = Provider<Geocoder>((_) => (place) async {
      final found =
          await locationFromAddress(place).timeout(const Duration(seconds: 8));
      return found.isEmpty
          ? null
          : (found.first.latitude, found.first.longitude);
    });

const _cities = {
  'hyderabad': 'Hyderabad', 'secunderabad': 'Secunderabad', //
  'bengaluru': 'Bengaluru', 'bangalore': 'Bengaluru', 'chennai': 'Chennai',
  'mumbai': 'Mumbai', 'delhi': 'Delhi', 'kolkata': 'Kolkata', 'pune': 'Pune',
  'goa': 'Goa', 'kochi': 'Kochi', 'jaipur': 'Jaipur', 'vizag': 'Visakhapatnam',
  'visakhapatnam': 'Visakhapatnam', 'vijayawada': 'Vijayawada',
  'tirupati': 'Tirupati', 'warangal': 'Warangal', 'guntur': 'Guntur',
  'nellore': 'Nellore', 'rajahmundry': 'Rajahmundry', 'kakinada': 'Kakinada',
  'mysuru': 'Mysuru', 'mysore': 'Mysuru', 'coorg': 'Coorg', 'ooty': 'Ooty',
  'munnar': 'Munnar', 'manali': 'Manali', 'ladakh': 'Ladakh',
  'varanasi': 'Varanasi', 'udaipur': 'Udaipur', 'ahmedabad': 'Ahmedabad',
  'lucknow': 'Lucknow', 'indore': 'Indore', 'chandigarh': 'Chandigarh',
  'amritsar': 'Amritsar', 'rishikesh': 'Rishikesh',
  'pondicherry': 'Puducherry', 'puducherry': 'Puducherry', 'dubai': 'Dubai',
  'singapore': 'Singapore', 'bali': 'Bali', 'bangkok': 'Bangkok',
  'paris': 'Paris', 'london': 'London', 'tokyo': 'Tokyo',
};

String? cityIn(String text) {
  final lower = text.toLowerCase();
  for (final MapEntry(:key, :value) in _cities.entries) {
    // Whole words, plus the start of a hashtag such as #hyderabadfood. Short
    // names stay whole there too, or #goals would mean Goa.
    final tag = key.length > 4 ? '|#$key' : '';
    if (RegExp('(?<![a-z])$key(?![a-z])$tag').hasMatch(lower)) return value;
  }
  return null;
}

/// True for "Hyderabad", which says nothing about where in Hyderabad.
bool isJustACity(String name) => _cities.containsValue(name.trim());

/// Places written in the text, best first. A line marked as a location always
/// counts. A bare city only counts when [aboutPlaces] is set, since cricket or
/// news posts name cities too.
List<String> placeHints(String text, {bool aboutPlaces = false}) {
  final city = cityIn(text);
  final hints = <String>[];
  final marked = RegExp(
    r'(?:📍|📌|\b(?:location|address|where|venue|place)\s*[:\-–])\s*:?\s*([^\n📍📌]+)',
    caseSensitive: false,
    unicode: true,
  );
  for (final match in marked.allMatches(text)) {
    final name = match
        .group(1)!
        .replaceAll(RegExp(r'[#@]\S+|https?://\S+'), ' ')
        .replaceAll(RegExp(r"[^\p{L}\p{N}\p{M}\s,.&'()/-]", unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s,.\-/]+|[\s,.\-/]+$'), '');
    if (name.length < 3 || name.length > 90) continue;
    if (RegExp(r'\b(bio|link|dm|comments?)\b', caseSensitive: false)
        .hasMatch(name)) {
      continue;
    }
    if (city != null && cityIn(name) == null) hints.add('$name, $city');
    hints.add(name);
  }
  if (city != null && (aboutPlaces || hints.isNotEmpty)) hints.add(city);
  return hints.toSet().toList();
}

/// Reads the place out of a full Google Maps link.
({String name, double? latitude, double? longitude})? mapsPlace(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (!RegExp(r'(^|\.)google\.[a-z.]+$').hasMatch(host) ||
      !(host.startsWith('maps.') || uri.path.startsWith('/maps'))) {
    return null;
  }
  // !3d..!4d.. is the pin itself; @.. is only where the map was centred.
  final pin = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)').firstMatch(url) ??
      RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(url) ??
      RegExp(r'[?&](?:q|query|ll)=(-?\d+\.\d+)(?:,|%2C)(-?\d+\.\d+)',
              caseSensitive: false)
          .firstMatch(url);
  final segments = uri.pathSegments;
  final at = segments.indexOf('place');
  var name = at >= 0 && at + 1 < segments.length
      ? segments[at + 1]
      : uri.queryParameters['q'] ?? uri.queryParameters['query'] ?? '';
  name = name.replaceAll('+', ' ').trim();
  if (RegExp(r'^-?[\d.]+,\s*-?[\d.]+$').hasMatch(name)) name = '';
  if (name.isEmpty && pin == null) return null;
  return (
    name: name,
    latitude: pin == null ? null : double.parse(pin.group(1)!),
    longitude: pin == null ? null : double.parse(pin.group(2)!),
  );
}

Future<FoundPlace?> findPlace(
  Geocoder geocode, {
  required String url,
  required String text,
  bool aboutPlaces = false,
}) async {
  final maps = mapsPlace(url);
  if (maps != null && maps.latitude != null) {
    return FoundPlace(maps.name.isEmpty ? 'Dropped pin' : maps.name,
        maps.latitude!, maps.longitude!);
  }
  final hints = [
    if (maps != null) maps.name,
    ...placeHints(text, aboutPlaces: aboutPlaces),
  ];
  for (final hint in hints.take(4)) {
    try {
      final at = await geocode(hint);
      if (at != null) return FoundPlace(hint, at.$1, at.$2);
    } catch (_) {} // not a place, or no internet: try the next one
  }
  return null;
}
