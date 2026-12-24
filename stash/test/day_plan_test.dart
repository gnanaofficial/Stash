import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/services/day_plan.dart';
import 'package:stash/core/services/map_spots.dart';
import 'package:stash/core/services/nearby_alerts.dart';

PlaceModel _place(String name, String kind, double north,
        {bool visited = false, bool saved = true, String? id}) =>
    PlaceModel(
      id: id ?? name,
      name: name,
      category: kind,
      city: 'Hyderabad',
      address: 'Road 1',
      latitude: 17.40 + north,
      longitude: 78.47,
      isSaved: saved,
      isVisited: visited,
    );

List<MapSpot> _spots(List<PlaceModel> places) => buildSpots(const [], places);

void main() {
  // A Thursday morning.
  final now = DateTime(2026, 12, 24, 8);
  PlanRequest? read(String text, [DateTime? at]) =>
      PlanRequest.parse(text, at ?? now);

  group('understands what was asked', () {
    test('day and city', () {
      for (final (text, day, city) in [
        ("I'm free Saturday in Hyderabad", 26, 'Hyderabad'),
        ('I\u2019m free on saturday in hyd', 26, 'Hyderabad'),
        ('plan my day', 24, null),
        ('Plan a day out in Nagpur tomorrow', 25, 'Nagpur'),
        ('plan the weekend in bangalore', 26, 'Bengaluru'),
        ('what can I do in Chennai on Sunday?', 27, 'Chennai'),
        ('itinerary for goa', 24, 'Goa'),
        ('plan my evening near me', 24, null),
        ('plan Thursday in Mysore', 24, 'Mysuru'),
        ('i am free in Saturday', 26, null),
        ('i am free on saturday in the evening', 26, null),
        ("I'm free at home tomorrow", 25, null),
        ("i'm free to travel on sunday", 27, null),
        ('Plan my day in nowhereland in Nagpur', 24, 'Nagpur'),
        ('i am free in saturday in warangal', 26, 'Warangal'),
        ('plan my day for the family', 24, null),
        ('itinerary for nagpur', 24, 'Nagpur'),
      ]) {
        final asked = read(text)!;
        expect((asked.day.day, asked.city), (day, city), reason: text);
      }
    });

    test('leaves other questions alone', () {
      for (final text in [
        'find my itinerary reels', 'show saturday saves', 'Latest saves', //
        'plan', 'delete day out in goa', 'business plan template', 'dosa',
        'what did I save today', 'saved this week', 'Sort my inbox', 'Help',
      ]) {
        expect(read(text), isNull, reason: text);
      }
    });

    test('part of the day, and a day that is almost over', () {
      expect(read('plan my evening')!.slots, {4, 5});
      expect(read('plan my day', DateTime(2026, 12, 24, 14))!.slots, {3, 4, 5});
      final late = read('plan my day', DateTime(2026, 12, 24, 22))!;
      expect((late.day.day, late.slots.length), (25, 6));
      expect(late.dayName(DateTime(2026, 12, 24, 22)), 'Tomorrow');
      expect(read('plan saturday in goa')!.dayName(now), 'Saturday');
    });
  });

  group('puts a day together', () {
    const all = {0, 1, 2, 3, 4, 5};

    test('meals at mealtimes, sights between, nearest first', () {
      final stops = planStops(
        _spots([
          _place('Far fort', 'experience', 0.20),
          _place('Biryani', 'food', 0.03),
          _place('Museum', 'experience', 0.02),
          _place('Hotel', 'hotel', 0),
          _place('Coffee', 'cafe', 0.01),
          _place('Dinner', 'food', 0.21),
        ]),
        all,
        start: const LatLng(17.40, 78.47),
      );
      expect([
        for (final s in stops) '${s.time} ${s.name}'
      ], [
        '9:30 AM Coffee',
        '11:00 AM Museum',
        '1:00 PM Biryani',
        '3:00 PM Far fort',
        '7:30 PM Dinner',
      ]);
    });

    test('one place to eat is kept for lunch; five cafes still make a day', () {
      expect(planStops(_spots([_place('A', 'food', 0)]), all).single.time,
          '1:00 PM');
      final cafes = [
        for (var i = 0; i < 8; i++) _place('Cafe $i', 'cafe', i / 100)
      ];
      final stops = planStops(_spots(cafes), all);
      expect(stops.length, 6);
      expect(stops.map((s) => s.name).toSet().length, 6);
      expect(planStops(_spots([_place('H', 'hotel', 0)]), all), isEmpty);
    });

    test('sights fill what saved places leave open, and meals follow', () {
      PlaceModel sight(String name, double north,
              {String id = 'wiki_', bool visited = false}) =>
          _place(name, 'experience', north,
              saved: false, id: '$id$name', visited: visited);
      final saved = _spots([_place('My museum', 'experience', 0.02)]);
      final extra = suggestions([
        sight('Char Minar Gate', 0.03),
        sight('City Stadium', 0.02),
        sight('2012 protests', 0.02),
        sight('Unknown wall', 0.02, id: 'osm_'), // no page of its own
        sight('Fort', 0.05),
        sight('My Museum', 0.02),
        sight('Seen', 0.02, visited: true),
        sight('Palace', 0.04),
      ], saved);
      final stops = withMeals(planStops(saved, all, extra: extra), all);
      expect([
        for (final s in stops) '${s.time} ${s.name}${s.isNew ? ' new' : ''}'
      ], [
        '9:30 AM Char Minar Gate new',
        '11:00 AM My museum',
        '1:00 PM Lunch near My museum',
        '3:00 PM Palace new',
        '5:00 PM Fort new',
        '7:30 PM Dinner near Fort',
      ]);
      expect(stops[2].mealSearch.queryParameters['query'],
          'restaurants near My museum, Hyderabad');
      final plan = DayPlan('x', stops);
      expect(plan.visits.length, 4);
      expect(plan.route.queryParameters['waypoints']!.split('|').length, 2);
      expect(withMeals(planStops(saved, {0, 1}), {0, 1}).length, 1);
    });

    test('the route visits every stop in order', () {
      final stops = planStops(
          _spots([
            _place('A', 'cafe', 0),
            _place('B', 'experience', 0.01),
            _place('C', 'food', 0.02, id: 'rough_c'),
          ]),
          all);
      final far = DayPlan('x', stops).route.queryParameters;
      expect(far['origin'], '17.4,78.47');
      expect(far['waypoints'], '17.41,78.47');
      expect(far['destination'], 'C, Road 1, Hyderabad');
      final here = DayPlan('x', stops, fromHere: true).route.queryParameters;
      expect(here.containsKey('origin'), isFalse);
      expect(here['waypoints'], '17.4,78.47|17.41,78.47');
      expect(DayPlan('x', [stops.first], fromHere: true).route.queryParameters,
          isNot(contains('waypoints')));
    });
  });

  test('alerts only for exact places still to visit, nearest first', () {
    ResourceModel reel(String id, String place, double north) => ResourceModel(
          id: id,
          collectionId: 'c',
          url: 'https://a.com/$id',
          title: 'Reel $id',
          createdAt: now,
          locationName: place,
          latitude: 17.6 + north,
          longitude: 78.47,
        );
    final linked = _place('Linked', 'cafe', 0.05)..linkedResourceIds = ['r1'];
    final spots = alertSpots(
      [reel('r1', 'Ram Ki Bandi, Hyderabad', 0), reel('r2', 'Hyderabad', 0.1)],
      [
        linked,
        _place('Seen', 'cafe', 0.01, visited: true),
        _place('Not saved', 'cafe', 0.02, saved: false),
        _place('Rough', 'cafe', 0.03, id: 'rough_x'),
        _place('Close', 'cafe', 0.001),
        for (var i = 0; i < 120; i++) _place('P$i', 'cafe', 1 + i / 10),
      ],
      me: const LatLng(17.40, 78.47),
    );
    expect(spots.length, 95); // Android allows 100
    expect(spots.take(3).map((s) => (s['name'], s['from'])), [
      ('Close', ''),
      ('Linked', 'Reel r1'),
      ('Ram Ki Bandi', 'Reel r1'),
    ]);
  });
}
