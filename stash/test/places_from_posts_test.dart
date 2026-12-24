import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/services/city_places.dart';
import 'package:stash/core/services/map_spots.dart';
import 'package:stash/core/services/reel_places.dart';

ResourceModel _post(String description,
        {String title = '', String notes = ''}) =>
    ResourceModel(
      id: 'r',
      collectionId: 'c',
      url: 'https://www.instagram.com/reel/x',
      title: title,
      description: description,
      notes: notes,
      createdAt: DateTime(2026),
    );

List<String>? _read(String text, {String title = '', String notes = ''}) =>
    placesInPost(_post(text, title: title, notes: notes))
        ?.map((p) => '$p')
        .toList();

PlaceModel _place(String id, double lat, double lng) => PlaceModel(
    id: id,
    name: id,
    category: 'cafe',
    city: 'Bengaluru',
    address: '',
    latitude: lat,
    longitude: lng,
    isSaved: true);

Map<String, dynamic> _feature(String name, double lat, double lng,
        {String key = 'amenity', String value = 'cafe', int id = 1}) =>
    {
      'geometry': {
        'coordinates': [lng, lat]
      },
      'properties': {
        'name': name,
        'osm_key': key,
        'osm_value': value,
        'osm_type': 'N',
        'osm_id': id,
      },
    };

void main() {
  group('reads the places a post lists', () {
    test('numbers, areas and descriptions', () {
      expect(
        _read('1,234 likes, 12 comments - foodie on January 3, 2026: "Top 5 '
            'cafes in Bengaluru \u2615\n\n'
            '1. Third Wave Coffee, Koramangala - best cold brew\n'
            '2. Dyu Art Cafe\n\u{1F4CD} Koramangala\n'
            '3) Brahmin\u2019s Coffee Bar (Shankarapuram)\n'
            '4. The Rameshwaram Cafe \u{1F525}\u{1F525}\n'
            '5. @araku.coffee\n\nSave this! #bangalorefood"'),
        [
          'Third Wave Coffee | Koramangala | Bengaluru',
          'Dyu Art Cafe | Koramangala | Bengaluru',
          'Brahmin\u2019s Coffee Bar | Shankarapuram | Bengaluru',
          'The Rameshwaram Cafe | Bengaluru',
          'araku coffee | Bengaluru',
        ],
      );
    });

    test('emoji numbers, and a caption joined into one line', () {
      expect(
        _read('Best biryani in Hyderabad 1\uFE0F\u20E3 Shah Ghouse '
            '2\uFE0F\u20E3 Cafe Bahar 3\uFE0F\u20E3 Paradise'),
        [
          'Shah Ghouse | Hyderabad',
          'Cafe Bahar | Hyderabad',
          'Paradise | Hyderabad'
        ],
      );
      expect(_read('', title: 'Pubs in Pune: 1. Toit 2. Effingut'),
          ['Toit | Pune', 'Effingut | Pune']);
    });

    test('pins, bullets and countdowns', () {
      expect(
          _read(
              'Weekend in Goa\n\u{1F4CD}Thalassa, Siolim\n\u{1F4CD}Gunpowder'),
          ['Thalassa | Siolim | Goa', 'Gunpowder | Goa']);
      expect(
          _read('Temples to visit in Tirupati\n- Govindaraja Temple\n- ISKCON'),
          ['Govindaraja Temple | Tirupati', 'ISKCON | Tirupati']);
      expect(_read('Cafes in Jaipur\n3. Tapri\n2. Nibs\n1. Curious Life'),
          ['Tapri | Jaipur', 'Nibs | Jaipur', 'Curious Life | Jaipur']);
    });

    test('towns of a region are not mistaken for its city', () {
      expect(_read('Places to visit in Kerala\n1. Munnar\n2. Alleppey'),
          ['Munnar | Kerala', 'Alleppey | Kerala']);
      expect(_read('Best cafes\n1. Roast, Hyderabad\n2. Toit, Bangalore'),
          ['Roast | Hyderabad', 'Toit | Bengaluru']);
    });

    test('a list typed into the note counts too', () {
      expect(_read('', notes: 'cafes in hyderabad\n1. Roast CCX\n2. Aromale'),
          ['Roast CCX | Hyderabad', 'Aromale | Hyderabad']);
    });

    test('ignores lists that are not places to go', () {
      for (final text in [
        'Hyderabad biryani recipe\n1. Soak the rice\n2. Fry onions',
        'Coding tips\n1. Learn Git\n2. Read docs',
        'Best cafes ever\n1. Blue\n2. Green place', // no city
        'Top cafe in Bengaluru\n1. Dyu Art Cafe', // only one
        'Cafe in Bengaluru open 10:30 to 11:30, rated 4.5',
        'Food in Pune\n- link in bio\n- follow me',
        '',
      ]) {
        expect(_read(text), isNull, reason: text);
      }
    });
  });

  group('finds a listed place on the map', () {
    const city = City('Bengaluru', '', 12.9768, 77.5901);
    CityPlaces answering(Map<String, List<Map<String, dynamic>>> answers) =>
        CityPlaces(
            client: MockClient((r) async => http.Response(
                jsonEncode(
                    {'features': answers[r.url.queryParameters['q']] ?? []}),
                200)));

    test('takes the branch in the area it names', () async {
      final map = answering({
        'Koramangala': [
          _feature('Koramangala', 12.9357, 77.6241,
              key: 'place', value: 'suburb')
        ],
        'Third Wave Coffee': [
          _feature('Third Wave Coffee', 12.9717, 77.5958, id: 1),
          _feature('Third Wave Coffee Roasters', 12.9347, 77.6296, id: 2),
        ],
      });
      final near =
          await map.named('Third Wave Coffee', city, area: 'Koramangala');
      expect((near!.id, near.category), ('osm_N2', 'cafe'));
      expect((await map.named('Third Wave Coffee', city))!.id, 'osm_N1');
    });

    test('falls back to the area, and never to something else', () async {
      final map = answering({
        'Koramangala': [
          _feature('Koramangala', 12.9357, 77.6241,
              key: 'place', value: 'suburb')
        ],
        'Blue Cafe': [_feature('Red Cafe', 12.97, 77.59)],
        'Cafe Bahar': [_feature('Cafe Bahar', 39.04, 63.58)], // Turkmenistan
        'Cubbon Park': [
          _feature('Cubbon Park', 12.98, 77.597, key: 'railway', value: 'stop'),
          _feature('Cubbon Park', 12.974, 77.592,
              key: 'leisure', value: 'park', id: 7),
        ],
      });
      expect(await map.named('Blue Cafe', city), isNull);
      expect(await map.named('Cafe Bahar', city), isNull);
      expect((await map.named('Cubbon Park', city))!.id, 'osm_N7');
      final rough = (await map.named('Blue Cafe', city, area: 'Koramangala'))!;
      expect(rough.isRough, isTrue);
      expect(rough.mapsQuery, 'Blue Cafe, Koramangala, Bengaluru');
    });

    test('knows the same name spelled a little differently', () {
      expect(sameName('Brahmin\u2019s Coffee Bar', "Brahmin's Coffee Bar"),
          isTrue);
      expect(sameName('araku coffee', 'Araku Coffee'), isTrue);
      expect(sameName('The Cafe', 'The Cafe'), isTrue);
      expect(sameName('Blue Tokai', 'Tokai Street Kitchen'), isFalse);
      expect(cityName('hyd'), 'Hyderabad');
      expect(cityName('nagpur city'), 'Nagpur City');
    });
  });

  test('neighbours on one street all stay on the map', () {
    final item = _post('')
      ..latitude = 12.93571
      ..longitude = 77.62411;
    final spots = buildSpots([
      item
    ], [
      _place('a', 12.93571, 77.62411),
      _place('b', 12.93572, 77.62412),
    ]);
    expect(spots.map((s) => s.name), ['a', 'b']);
    expect(spots.expand((s) => s.items), [item]);
    expect(spots.first.distanceFrom(const LatLng(12.93571, 77.62411)), 0);
  });
}
