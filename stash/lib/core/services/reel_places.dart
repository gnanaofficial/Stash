import '../models/resource.dart';
import 'place_finder.dart';

/// One place named in a post, before it is looked up on the map.
class ListedPlace {
  final String name;

  /// Part of town written next to the name, or empty.
  final String area;

  /// City or region the post is about.
  final String region;

  const ListedPlace(this.name, this.region, {this.area = ''});

  @override
  String toString() => [name, if (area.isNotEmpty) area, region].join(' | ');
}

/// The places a saved post lists, such as "Top 5 cafes in Bengaluru". Null
/// when it names fewer than two.
// ponytail: fixed rules, free and instant. Captions written as flowing text
// are missed; those would need the AI.
List<ListedPlace>? placesInPost(ResourceModel r) {
  final all = '${r.notes}\n${r.title}\n${r.description}';
  // Lists ask this for every row they draw.
  final before = _read[r];
  if (before != null && before.$1 == all) return before.$2;
  final found = _placesInPost(r, all);
  _read[r] = (all, found);
  return found;
}

final _read = Expando<(String, List<ListedPlace>?)>();

List<ListedPlace>? _placesInPost(ResourceModel r, String all) {
  for (final text in [r.notes, r.description, r.title]) {
    final found = listedPlaces(text, context: all);
    if (found.length > 1) return found;
  }
  return null;
}

final _about = RegExp(
  r'\b(caf[eé]s?|coffee|restaurants?|eat|eateries|food|foodie|places?|spots?|'
  r'visit|hotels?|resorts?|stays?|pubs?|bars?|brewer(y|ies)|baker(y|ies)|'
  r'temples?|beach(es)?|treks?|shops?|shopping|markets?|museums?|gems|'
  r'itinerary|things to do|brunch|breakfast|biryani|dosa|desserts?)\b',
  caseSensitive: false,
);
final _recipe = RegExp(
  r'\b(ingredients?|recipe|tbsp|tsp|tablespoons?|teaspoons?|cups? of|grams|preheat|marinate)\b',
  caseSensitive: false,
);

const _keycap = '\uFE0F?\u20E3';
final _numbered = RegExp(
  '^[^\\p{L}\\p{N}#]*(?:#(\\d{1,2})\\b[.):]?|(\\d{1,2})(?:$_keycap[.):]?|\\s*[.):\\-\u2013](?!\\d)))\\s*(.+)\$',
  unicode: true,
);
final _pinned = RegExp('^[^\\p{L}\\p{N}]*[\u{1F4CD}\u{1F4CC}]\\s*:?\\s*(.+)\$',
    unicode: true);
final _bulleted = RegExp(
  '^\\s*(?:[-*\u2022\u25CF\u25AA\u25E6\u2023\u27A1\u2192\u2705\u2B50\u2728\u{1F449}\u{1F538}\u{1F539}\u2615]\uFE0F?)\\s*(.+)\$',
  unicode: true,
);

/// Reads a numbered, pinned or bulleted list of places out of [text].
/// [context] is everything known about the post, to tell which city it is.
List<ListedPlace> listedPlaces(String text, {String? context}) {
  final whole = context ?? text;
  if (_recipe.hasMatch(whole)) return const [];
  // Some sites join the whole caption into one line.
  final lines = text
      .replaceAllMapped(
          RegExp('[ \\t]+(?=\\d{1,2}(?:$_keycap|[.)]\\s)|[\u{1F4CD}\u{1F4CC}])',
              unicode: true),
          (_) => '\n')
      .split('\n');

  var items = _inOrder([
    for (final (i, line) in lines.indexed)
      if (_numbered.firstMatch(line) case final m?)
        (i, int.parse(m.group(1) ?? m.group(2)!), m.group(3)!),
  ]);
  if (items.length < 2) items = _marked(lines, _pinned);
  final pinned = items.length > 1 && _pinned.hasMatch(lines[items.first.$1]);
  if (items.length < 2) items = _marked(lines, _bulleted);
  if (items.length < 2 || !pinned && !_about.hasMatch(whole)) return const [];

  // The city comes from the rest of the post: a list of towns names many.
  final listed = {for (final item in items) item.$2.trim()};
  var rest = whole;
  for (final line in listed) {
    rest = rest.replaceAll(line, ' ');
  }
  final region = _regionIn(rest);

  final found = <ListedPlace>[];
  final seen = <String>{};
  for (final (at, line) in items) {
    final (name, next) = _split(line);
    if (name.isEmpty) continue;
    var area = next;
    // "1. Cafe Bahar", and its address on the next line behind a pin.
    if (!pinned && at + 1 < lines.length) {
      final below = _pinned.firstMatch(lines[at + 1])?.group(1);
      if (below != null) area = _split(below).$1;
    }
    final city = cityIn(area);
    final where = city ?? region ?? cityIn(line);
    if (where == null || !seen.add(name.toLowerCase())) continue;
    found.add(ListedPlace(name, where, area: city == null ? area : ''));
  }
  return found.take(20).toList();
}

List<(int, String)> _marked(List<String> lines, RegExp mark) => [
      for (final (i, line) in lines.indexed)
        if (mark.firstMatch(line)?.group(1) case final rest?) (i, rest),
    ];

/// Keeps 1, 2, 3 or a countdown, so stray numbers are not taken for places.
List<(int, String)> _inOrder(List<(int, int, String)> lines) {
  List<(int, String)> run(int from, int step) {
    final kept = <(int, String)>[];
    var next = from;
    for (final (at, number, rest) in lines) {
      if (number != next) continue;
      kept.add((at, rest));
      next += step;
    }
    return kept;
  }

  if (lines.isEmpty) return const [];
  final up = run(1, 1);
  final down = run(lines.first.$2, -1);
  return down.length > up.length ? down : up;
}

final _notAName = RegExp(
  r'^(link|dm|comment|follow|save|share|tag|like|subscribe|send|location|address|timings?|price|cost|open)\b',
  caseSensitive: false,
);

/// The name, and what may be its area: "Cafe Bahar, Basheerbagh - biryani".
(String, String) _split(String line) {
  final handle = RegExp(r'@([\w.]+)').firstMatch(line)?.group(1);
  final parts = line
      .replaceAll(RegExp(r'https?://\S+|[#@]\S+'), ' ')
      .split(RegExp(
          '\\s[-\u2013\u2014~]+\\s|[,|:(\\[\u{1F4CD}\u{1F4CC}\u2192!?]|\\.\\s',
          unicode: true))
      .map(_tidy)
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty && handle != null) {
    parts.add(_tidy(handle.replaceAll(RegExp(r'[_.]+'), ' ')));
  }
  if (parts.isEmpty) return ('', '');
  final name = parts.first;
  if (name.length < 3 ||
      name.length > 60 ||
      name.split(' ').length > 7 ||
      _notAName.hasMatch(name) ||
      !RegExp(r'\p{L}{2}', unicode: true).hasMatch(name)) {
    return ('', '');
  }
  final next = parts.length > 1 ? parts[1] : '';
  return (name, next.split(' ').length <= 4 ? next : '');
}

String _tidy(String text) => text
    .replaceAll(RegExp(r"[^\p{L}\p{N}\p{M}\s.&'\u2019/-]", unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r"^[\s.&'/-]+|[\s.&/-]+$"), '');

/// A known city, or whatever follows "in" when it is written like a name.
String? _regionIn(String text) {
  final known = cityIn(text);
  if (known != null) return known;
  final named = RegExp(
    r'\b(?:in|around|near|across|of|to)\s+((?!January|February|March|April|May|June|July|August|September|October|November|December|Instagram|India\b|The\b|My\b)\p{Lu}\p{L}{2,}(?:\s\p{Lu}\p{L}{2,})?)',
    unicode: true,
  ).firstMatch(text);
  return named?.group(1);
}

final _kindWords = {
  'cafe': RegExp(r'\b(caf[eé]s?|coffee|chai|tea|baker(y|ies)|desserts?)\b',
      caseSensitive: false),
  'food': RegExp(
      r'\b(food|foodie|eat|restaurants?|biryani|dosa|idli|tiffins?|breakfast|brunch|lunch|dinner|pubs?|bars?|brewer(y|ies)|mess|dhaba|pizza|burgers?|thali)\b',
      caseSensitive: false),
  'hotel': RegExp(r'\b(hotels?|resorts?|hostels?|homestays?|villas?)\b',
      caseSensitive: false),
  'shopping': RegExp(
      r'\b(shop|shops|shopping|markets?|malls?|bazaa?r|boutiques?|store)\b',
      caseSensitive: false),
};

/// What kind of place words describe, when the map does not say.
String guessKind(String text) =>
    _kindWords.entries
        .where((e) => e.value.hasMatch(text))
        .map((e) => e.key)
        .firstOrNull ??
    'experience';
