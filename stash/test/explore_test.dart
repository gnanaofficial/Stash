import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/providers/explore_provider.dart';
import 'package:stash/core/providers/places_provider.dart';
import 'package:stash/core/services/city_places.dart';
import 'package:stash/core/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

const tirupati = City('Tirupati', 'Andhra Pradesh', 13.63, 79.42);
const chennai = City('Chennai', 'Tamil Nadu', 13.08, 80.27);

class FakePlaces extends CityPlaces {
  bool down = false;
  int loads = 0;

  @override
  Future<City?> cityAt(double lat, double lng) async => down
      ? throw Exception('down')
      : City(lat > 13.3 ? 'Tirupati' : 'Chennai', '', lat, lng, auto: true);

  @override
  Future<List<PlaceModel>> load(City city,
      {bool sights = false, void Function()? onGap}) async {
    if (down) throw Exception('down');
    loads++;
    return [
      PlaceModel(
          id: 'osm_${city.name}',
          name: '${city.name} Cafe',
          category: 'cafe',
          city: city.name,
          address: 'Main Road',
          rating: 0,
          priceLevel: '',
          latitude: city.latitude,
          longitude: city.longitude),
    ];
  }
}

void main() {
  group('reading place data', () {
    test('keeps named places and builds a clean address', () {
      final places = parsePhoton({
        'features': [
          {
            'properties': {
              'osm_type': 'N',
              'osm_id': 1,
              'name': ' Thirupati  Bhimas ',
              'street': ', G.Car Street,',
              'city': 'Tirupati',
            },
            'geometry': {
              'coordinates': [79.41, 13.62]
            },
          },
          {
            'properties': {'osm_type': 'N', 'osm_id': 2, 'street': 'x'},
            'geometry': {
              'coordinates': [79.41, 13.62]
            },
          },
        ],
      }, 'food', tirupati);
      expect(places.single.name, 'Thirupati Bhimas');
      expect(places.single.address, 'G.Car Street, Tirupati');
      expect(places.single.latitude, 13.62);
      expect(places.single.rating, 0, reason: 'never invent a rating');
    });

    test('shows sights from Wikipedia, not offices or districts', () {
      Map<String, Object?> page(int id, String title, String? about,
              {bool photo = true}) =>
          {
            'pageid': id,
            'title': title,
            'description': about,
            'coordinates': [
              {'lat': 13.6, 'lon': 79.4}
            ],
            if (photo) 'thumbnail': {'source': 'https://i/$id.jpg'},
          };
      final names = parseWikipedia({
        'query': {
          'pages': [
            page(1, 'Venkateswara Temple, Tirumala',
                'Hindu temple in Andhra Pradesh, India'),
            page(2, 'Tirupati', 'City in Andhra Pradesh, India'),
            page(3, 'Tirupati Lok Sabha constituency',
                'Constituency of the Indian parliament'),
            page(4, 'Sri Venkateswara Zoological Park',
                'Zoo in Andhra Pradesh, India'),
            page(5, 'Kapila Theertham', 'Hindu temple in India', photo: false),
            page(6, 'Madras Medical College',
                'Medical school and hospital in Chennai, India'),
            page(7, 'Tirumala', 'Temple town in Andhra Pradesh'),
            page(8, 'Swami Pushkarini', null),
            page(9, 'Chennai', 'Capital of Tamil Nadu, India'),
          ],
        },
      }, tirupati)
          .map((p) => p.name);
      expect(names, [
        'Venkateswara Temple',
        'Sri Venkateswara Zoological Park',
        'Tirumala'
      ]);
    });

    test('names the city from the phone first, then from addresses', () async {
      final online = MockClient((request) async => http.Response(
          jsonEncode({
            'features': request.url.queryParameters.containsKey('layer')
                ? <Object>[]
                : [
                    for (var i = 0; i < 2; i++)
                      {
                        'properties': {
                          'county': 'Chennai District',
                          'state': 'Tamil Nadu',
                        },
                      },
                  ],
          }),
          200));
      Future<String?> name(CityNamer? phone) async =>
          (await CityPlaces(client: online, nameCity: phone).cityAt(13, 80))
              ?.name;
      expect(
          await name((_, __) async => ('Guntur', 'Andhra Pradesh')), 'Guntur');
      expect(await name((_, __) async => null), 'Chennai');
      expect(await name((_, __) async => throw Exception()), 'Chennai');
    });

    test('tells cities with the same name apart', () {
      Map<String, Object?> city(String state, String country, String code) => {
            'properties': {
              'name': 'Salem',
              'state': state,
              'country': country,
              'countrycode': code,
            },
            'geometry': {
              'coordinates': [1, 2]
            },
          };
      final found = parseCities({
        'features': [
          city('Tamil Nadu', 'India', 'IN'),
          city('Tamil Nadu', 'India', 'IN'),
          city('Oregon', 'United States', 'US'),
        ],
      });
      expect(
          found.map((c) => c.region), ['Tamil Nadu', 'Oregon, United States']);
    });
  });

  test('estimates a price range from the type and name of a place', () {
    String price(String kind, String type, [String name = 'X']) =>
        estimatePrice(kind, type, name);
    expect(price('experience', 'park'), 'Free');
    expect(price('experience', 'attraction'), '', reason: 'no fair guess');
    expect(price('food', 'fast_food'), '\u20b9');
    expect(price('food', 'restaurant'), '\u20b9\u20b9');
    expect(price('food', 'restaurant', 'Sri Udupi Tiffins'), '\u20b9');
    expect(price('hotel', 'hotel', 'Taj Tirupati'), '\u20b9\u20b9\u20b9');
    expect(price('hotel', 'hotel', 'Tajmahal Rooms'), '\u20b9\u20b9');
    final place = PlaceModel(
        id: 'a',
        name: 'A',
        category: 'food',
        city: 'C',
        address: '',
        latitude: 1,
        longitude: 2,
        priceLevel: '\u20b9');
    expect(placeFromJson(placeToJson(place)).priceLevel, '\u20b9');
  });

  group('explore', () {
    late ProviderContainer app;
    late FakePlaces source;
    (double, double)? phone;

    setUpAll(() => Hive.registerAdapter(PlaceModelAdapter()));
    setUp(() async {
      await Hive.openBox<dynamic>('app', bytes: Uint8List(0));
      await Hive.openBox<PlaceModel>('places', bytes: Uint8List(0));
      source = FakePlaces();
      phone = (13.63, 79.42);
    });
    tearDown(() async {
      app.dispose();
      await Hive.close();
    });

    Future<ExploreState> open() async {
      app = ProviderContainer(overrides: [
        cityPlacesProvider.overrideWithValue(source),
        locateProvider.overrideWithValue(() async => phone),
      ]);
      app.listen(exploreProvider, (_, __) {});
      await pumpEventQueue();
      return app.read(exploreProvider);
    }

    test('starts where the phone is and follows it to another city', () async {
      expect((await open()).city!.name, 'Tirupati');
      app.dispose();
      phone = (13.08, 80.27);
      final later = await open();
      expect(later.city!.name, 'Chennai');
      expect(later.places.single.name, 'Chennai Cafe');
    });

    test('a chosen city stays, wherever the phone is', () async {
      await open();
      await app.read(exploreProvider.notifier).choose(chennai);
      app.dispose();
      expect((await open()).city!.name, 'Chennai');
      expect(source.loads, 2, reason: 'the second visit uses the saved list');
      await app.read(exploreProvider.notifier).useMyLocation();
      expect(app.read(exploreProvider).city!.name, 'Tirupati');
    });

    test('asks for a city without location, and shows saved lists offline',
        () async {
      phone = null;
      final state = await open();
      expect((state.city, state.noLocation), (null, true));
      await app.read(exploreProvider.notifier).choose(tirupati);
      source.down = true;
      await app.read(exploreProvider.notifier).choose(tirupati, force: true);
      expect(app.read(exploreProvider).places, isNotEmpty);
      await app.read(exploreProvider.notifier).choose(chennai);
      expect(app.read(exploreProvider).failed, isTrue);
    });

    test('drops untouched sample places but keeps used ones', () async {
      final box = Hive.box<PlaceModel>('places');
      for (final p in defaultCuratedPlaces) {
        await box.put(p.id, p);
      }
      box.values.first.isVisited = true;
      await open();
      expect(app.read(placesProvider).length, 1);
    });
  });

  test('sign-in problems are explained in plain words', () {
    String say(String code, [String message = 'raw']) =>
        authMessage(AuthException(message, code: code));
    expect(say('invalid_credentials'), 'Wrong email or password.');
    expect(say('email_address_not_authorized'), contains('cannot send email'));
    expect(say('over_email_send_rate_limit'), contains('hour'));
    expect(say('unexpected_failure', 'Error sending confirmation email'),
        contains('could not be sent'));
    expect(say('something_new', 'Details'), 'Details');
  });
}
