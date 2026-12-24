import 'package:latlong2/latlong.dart';
import '../models/place.dart';
import 'city_places.dart';
import 'map_spots.dart';
import 'place_finder.dart';
import 'reel_places.dart';

/// "I'm free Saturday in Hyderabad", understood.
class PlanRequest {
  final DateTime day;

  /// Null when no city was named.
  final String? city;

  /// Asked for around the phone, whatever city was talked about before.
  final bool here;

  /// Which of [_slots] fit the time asked for.
  final Set<int> slots;

  const PlanRequest(this.day, this.city, this.slots, {this.here = false});

  static final _asks = RegExp(
    r"\bplan (my|a|the|an|our|out)\b.*\b(day|weekend|trip|outing|morning|afternoon|evening|today|tomorrow|(mon|tues|wednes|thurs|fri|satur|sun)day)\b"
    r"|\bplan (for )?(today|tomorrow|tonight|(mon|tues|wednes|thurs|fri|satur|sun)day|the weekend|a visit)\b"
    r"|\b(i'?m|i am|im|we'?re|we are) free\b|\bitinerary\b|\bday (out|trip) (in|at|around)\b"
    r"|\bwhat (can|should|to) (i |we )?(do|visit|see) (in|on|today|tomorrow|this)\b",
    caseSensitive: false,
  );
  static final _other = RegExp(
      r'^(find|search|show|list|delete|remove|move|create|add|how many)\b',
      caseSensitive: false);
  static const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// Null when [text] does not ask for a plan.
  static PlanRequest? parse(String text, DateTime now) {
    final asked = text.trim().toLowerCase().replaceAll('\u2019', "'");
    if (_other.hasMatch(asked) || !_asks.hasMatch(asked)) return null;
    bool says(String words) => RegExp('\\b($words)\\b').hasMatch(asked);

    final today = DateTime(now.year, now.month, now.day);
    DateTime inDays(int n) => DateTime(now.year, now.month, now.day + n);
    var slots = {
      if (says('morning')) ...{0, 1},
      if (says('afternoon')) ...{2, 3},
      if (says('evening|tonight|night')) ...{4, 5},
    };
    if (slots.isEmpty) slots = {0, 1, 2, 3, 4, 5};

    DateTime? day;
    if (says('today|tonight')) day = today;
    if (says('tomorrow')) day = inDays(1);
    if (says('weekend')) {
      day = now.weekday >= 6 ? today : inDays(6 - now.weekday);
    }
    for (final (i, name) in _days.indexed) {
      if (RegExp('\\b$name(day|sday|nesday|rsday|urday)?\\b').hasMatch(asked)) {
        day = inDays((i + 1 - now.weekday) % 7);
      }
    }
    day ??= today;
    if (day == today) {
      final left = slots.where((s) => _slots[s].$1 > now.hour).toSet();
      left.isEmpty ? day = inDays(1) : slots = left;
    }
    return PlanRequest(day, _city(asked), slots,
        here: says(
            'near me|nearby|near by|here|around me|my (city|area|location)'));
  }

  static String? _city(String asked) {
    final known = cityIn(asked);
    if (known != null) return known;
    // "in Saturday" and "at home" are not cities. The last one counts, so an
    // answer to "Which city?" replaces a name that was not understood.
    final named = RegExp(
      r"\b(?:in|at|around|near|visit|trip to|itinerary for)\s+(?!(?:the|my|our|a|an|me|here|by|home|town|office|work|"
      r"mornings?|afternoons?|evenings?|nights?|noon|today|tomorrow|tonight|weekends?|this|next|"
      r"mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun|(?:mon|tues|wednes|thurs|fri|satur|sun)days?)\b)"
      r"([\p{L}\p{M} ]+?)(?=\s+(?:in|on|at|this|next|for|today|tomorrow|tonight|with|and|from|mon|tue|wed|thu|fri|sat|sun)|\s*[,.!?]|\s*$)",
      unicode: true,
    ).allMatches(asked).lastOrNull?.group(1);
    return named == null ? null : cityName(named);
  }

  /// "Saturday", "Today" or "Tomorrow".
  String dayName(DateTime now) {
    final days = DateTime.utc(day.year, day.month, day.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays;
    return switch (days) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => const [
          'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
          'Saturday', 'Sunday',
        ][day.weekday - 1],
    };
  }
}

/// Hour, the time shown, what fits best, and what will do instead.
const _slots = <(int, String, Set<String>, Set<String>)>[
  (9, '9:30 AM', {'cafe'}, {'cafe', 'food', 'experience', 'shopping'}),
  (11, '11:00 AM', {'experience'}, {'cafe', 'food', 'experience', 'shopping'}),
  (13, '1:00 PM', {'food'}, {'cafe', 'food'}),
  (
    15,
    '3:00 PM',
    {'experience', 'shopping'},
    {'cafe', 'food', 'experience', 'shopping'}
  ),
  (
    17,
    '5:00 PM',
    {'cafe', 'shopping', 'experience'},
    {'cafe', 'food', 'experience', 'shopping'}
  ),
  (19, '7:30 PM', {'food'}, {'cafe', 'food'}),
];

class PlanStop {
  /// Which of [_slots] this is.
  final int slot;

  /// Where it is; for a meal, the stop it is close to.
  final MapSpot spot;

  /// "Lunch" or "Dinner" when nothing saved fits. Google Maps, which knows
  /// ratings and opening hours, then finds a place nearby.
  final String? meal;

  const PlanStop(this.slot, this.spot, {this.meal});

  String get time => _slots[slot].$2;
  String get name => meal == null ? _name : '$meal near $_name';
  String get _name => spot.name.split(',').first;

  /// Suggested from the map rather than saved by the user.
  bool get isNew => meal == null && spot.place != null && !spot.place!.isSaved;

  Uri get mealSearch => Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': [
          'restaurants near $_name',
          if ((spot.place?.city ?? '').isNotEmpty) spot.place!.city,
        ].join(', '),
      });
}

String spotKind(MapSpot spot) =>
    spot.place?.category ??
    guessKind([
      spot.name,
      for (final r in spot.items) '${r.title} ${r.tags.join(' ')}',
    ].join(' '));

class DayPlan {
  final String title;
  final List<PlanStop> stops;

  /// Saved places there that did not fit in one day.
  final int left;

  /// The day starts where the phone is now, rather than at the first stop.
  final bool fromHere;

  const DayPlan(this.title, this.stops, {this.left = 0, this.fromHere = false});

  /// The stops to travel to. Where to eat is chosen on the way.
  List<PlanStop> get visits => stops.where((s) => s.meal == null).toList();

  /// The whole route, in order, for Google Maps.
  Uri get route {
    final stops = visits;
    String at(PlanStop s) =>
        s.spot.place?.mapsQuery ??
        '${s.spot.at.latitude},${s.spot.at.longitude}';
    final between = stops.sublist(fromHere ? 0 : 1, stops.length - 1);
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      if (!fromHere) 'origin': at(stops.first),
      'destination': at(stops.last),
      if (between.isNotEmpty) 'waypoints': between.map(at).join('|'),
      'travelmode': 'driving',
    });
  }
}

/// Spots worth going to: an exact place, not just a city's name.
bool canVisit(MapSpot spot) => spot.place != null || !isJustACity(spot.name);

/// Wikipedia also has pages about events, offices and suburbs.
final _sight = RegExp(
  r'\b(temples?|mosque|masjid|church|cathedral|basilica|gurdwara|shrine|dargah|'
  r'monastery|stupa|fort|palace|mahal|haveli|museum|gallery|monument|memorial|'
  r'tombs?|mausoleum|tower|gate|arch|ruins|heritage|historic|building|'
  r'parks?|gardens?|zoo|zoological|aquarium|planetarium|lake|beach|hills?|'
  r'waterfalls?|caves?|dam|island|viewpoint|sanctuary|market|bazaa?r|mall|'
  r'restaurant|caf[eé])\b',
  caseSensitive: false,
);

/// The best-known sights of a city that are not [saved] yet.
List<MapSpot> suggestions(List<PlaceModel> places, List<MapSpot> saved) {
  final mine = {for (final s in saved) s.name.toLowerCase()};
  return places
      .where((p) =>
          p.id.startsWith('wiki_') &&
          !p.isVisited &&
          !mine.contains(p.name.toLowerCase()) &&
          _sight.hasMatch('${p.name} ${p.address}') &&
          !p.name.startsWith('Statue'))
      .take(6)
      .map((p) => MapSpot(p.name, LatLng(p.latitude, p.longitude), place: p))
      .toList();
}

/// Adds lunch and dinner near the stop before, where no place to eat is
/// planned for them.
List<PlanStop> withMeals(List<PlanStop> stops, Set<int> slots) => [
      ...stops,
      for (final (slot, meal) in const [(2, 'Lunch'), (5, 'Dinner')])
        if (slots.contains(slot) &&
            stops.isNotEmpty &&
            !stops.any((s) => s.slot == slot))
          PlanStop(
            slot,
            (stops.where((s) => s.slot < slot).lastOrNull ?? stops.first).spot,
            meal: meal,
          ),
    ]..sort((a, b) => a.slot.compareTo(b.slot));

/// Chooses a stop for each part of the day: meals at mealtimes, sights in
/// between, and always the nearest one that fits. [extra] places only take
/// the times that [spots] leave open.
List<PlanStop> planStops(List<MapSpot> spots, Set<int> slots,
    {LatLng? start, List<MapSpot> extra = const []}) {
  final free = spots.where((s) => spotKind(s) != 'hotel').toList();
  final more = [...extra];
  final foods = free.where((s) => spotKind(s) == 'food').length;
  final chosen = <int, MapSpot>{};
  final order = slots.toList()..sort();

  void fill(int slot, Set<String> kinds, List<MapSpot> from) {
    if (chosen.containsKey(slot)) return;
    final near = order.reversed
            .where((s) => s < slot && chosen[s] != null)
            .firstOrNull ??
        order.where((s) => s > slot && chosen[s] != null).firstOrNull;
    final at = near == null ? start : chosen[near]!.at;
    final fits = from.where((s) => kinds.contains(spotKind(s))).toList();
    if (fits.isEmpty) return;
    if (at != null) {
      fits.sort((a, b) => a.distanceFrom(at)!.compareTo(b.distanceFrom(at)!));
    }
    chosen[slot] = fits.first;
    from.remove(fits.first);
  }

  for (final slot in order) {
    // With enough places to eat, breakfast can be one of them.
    fill(slot, {..._slots[slot].$3, if (slot == 0 && foods > 2) 'food'}, free);
  }
  // Then whatever is left, so five saved cafes still make a day.
  for (final slot in order) {
    fill(slot, _slots[slot].$4, free);
  }
  for (final slot in order) {
    fill(slot, _slots[slot].$4, more);
  }
  return [
    for (final slot in order)
      if (chosen[slot] case final spot?) PlanStop(slot, spot),
  ];
}
