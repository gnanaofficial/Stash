import 'dart:convert';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:http/http.dart' as http;
import '../models/place.dart';
import 'place_finder.dart';

class City {
  final String name;
  final String region;
  final double latitude;
  final double longitude;

  /// Follows the phone instead of being picked by hand.
  final bool auto;

  const City(this.name, this.region, this.latitude, this.longitude,
      {this.auto = false});

  City copyWith({bool? auto}) =>
      City(name, region, latitude, longitude, auto: auto ?? this.auto);

  Map<String, dynamic> toJson() => {
        'name': name,
        'region': region,
        'lat': latitude,
        'lng': longitude,
        'auto': auto,
      };

  factory City.fromJson(Map<dynamic, dynamic> j) => City(
        j['name'] as String,
        j['region'] as String,
        (j['lat'] as num).toDouble(),
        (j['lng'] as num).toDouble(),
        auto: j['auto'] == true,
      );
}

/// Short names people type.
const _nicknames = {
  'tpt': 'Tirupati',
  'tpty': 'Tirupati',
  'hyd': 'Hyderabad',
  'blr': 'Bengaluru',
  'bglr': 'Bengaluru',
  'mas': 'Chennai',
  'vizag': 'Visakhapatnam',
  'vskp': 'Visakhapatnam',
  'bza': 'Vijayawada',
  'bom': 'Mumbai',
};

/// Popular choices shown before anything is typed.
const popularCities = [
  City('Tirupati', 'Andhra Pradesh', 13.6317, 79.4232),
  City('Chennai', 'Tamil Nadu', 13.0837, 80.2702),
  City('Hyderabad', 'Telangana', 17.3606, 78.4741),
  City('Bengaluru', 'Karnataka', 12.9768, 77.5901),
  City('Vijayawada', 'Andhra Pradesh', 16.5088, 80.6185),
  City('Visakhapatnam', 'Andhra Pradesh', 17.6936, 83.2921),
  City('Mumbai', 'Maharashtra', 19.0550, 72.8692),
  City('Delhi', 'Delhi', 28.6517, 77.2219),
];

/// City and state at a point, or null when unknown.
typedef CityNamer = Future<(String, String)?> Function(
    double latitude, double longitude);

/// Real places from OpenStreetMap (through Photon) and Wikipedia. Both are
/// free, need no key, and carry no ratings or prices, so none are shown.
class CityPlaces {
  CityPlaces({
    http.Client? client,
    this.nameCity,
    this.pause = const Duration(milliseconds: 1500),
  }) : _client = client ?? http.Client();
  final http.Client _client;

  final Duration pause;

  /// The phone's own address lookup, the most reliable at naming cities.
  final CityNamer? nameCity;

  static const _headers = {'User-Agent': 'Stash/1.0 (com.stash.stash)'};

  static const _kinds = <String, List<String>>{
    'food': ['amenity:restaurant', 'amenity:fast_food', 'amenity:food_court'],
    'cafe': ['amenity:cafe', 'amenity:ice_cream', 'shop:bakery'],
    'shopping': [
      'shop:mall', 'shop:department_store', 'shop:clothes', //
      'shop:supermarket', 'shop:books', 'amenity:marketplace',
    ],
    'hotel': ['tourism:hotel', 'tourism:guest_house', 'tourism:hostel'],
    'experience': [
      'tourism:attraction', 'tourism:museum', 'tourism:zoo', //
      'tourism:theme_park', 'tourism:viewpoint', 'leisure:park',
    ],
  };

  Future<dynamic> _get(Uri url) async {
    Future<http.Response> ask() => _client
        .get(url, headers: _headers)
        .timeout(const Duration(seconds: 10));
    var response = await ask();
    // The free map asks for a short pause after a few quick questions.
    for (var i = 1; i < 3 && {429, 503}.contains(response.statusCode); i++) {
      await Future<void>.delayed(pause * i);
      response = await ask();
    }
    if (response.statusCode != 200) {
      throw http.ClientException('${response.statusCode}', url);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Cities matching what was typed.
  Future<List<City>> search(String text) async {
    final typed = text.trim();
    if (typed.length < 2) return const [];
    final data = await _get(Uri.https('photon.komoot.io', '/api/', {
      'q': _nicknames[typed.toLowerCase()] ?? typed,
      'limit': '8',
      'lang': 'en',
      'layer': 'city',
    }));
    return parseCities(data);
  }

  /// The city around a point.
  Future<City?> cityAt(double latitude, double longitude) async {
    City here(String name, String region) =>
        City(name, region, latitude, longitude, auto: true);
    try {
      final named = await nameCity?.call(latitude, longitude);
      if (named != null) return here(named.$1, named.$2);
    } catch (_) {} // no address service on this phone: ask online instead

    Uri near(int radius, [Map<String, String> more = const {}]) =>
        Uri.https('photon.komoot.io', '/reverse', {
          'lat': latitude.toStringAsFixed(3),
          'lon': longitude.toStringAsFixed(3),
          'lang': 'en',
          'radius': '$radius',
          'limit': '5',
          ...more,
        });
    final found =
        parseCities(await _get(near(30, {'layer': 'city'}))).firstOrNull ??
            cityOfAddresses(await _get(near(10)));
    return found == null ? null : here(found.name, found.region);
  }

  /// The place called [name] in or around [near]. With an [area] the nearest
  /// branch is chosen, or the area itself when the map lacks the place. Null
  /// when nothing fits: a missing pin is better than a wrong one.
  Future<PlaceModel?> named(String name, City near,
      {String area = '',
      String kind = 'experience',
      double within = 150000}) async {
    double from((double, double) a, Map<dynamic, dynamic> f) =>
        Geolocator.distanceBetween(a.$1, a.$2, _lat(f), _lng(f));
    Future<List<Map<dynamic, dynamic>>> find(String q, (double, double) at,
            [Map<String, dynamic> more = const {}]) async =>
        [
          for (final f in (await _get(Uri.https('photon.komoot.io', '/api/', {
                'q': q,
                'lat': '${at.$1}',
                'lon': '${at.$2}',
                'limit': '10',
                'lang': 'en',
                ...more,
              })))['features'] as List? ??
              const [])
            if (sameName(q, '${f['properties']['name'] ?? ''}') &&
                from((near.latitude, near.longitude), f as Map) < within)
              f,
        ];

    final centre = (near.latitude, near.longitude);
    final part = area.isEmpty
        ? null
        : (await find(area, centre, {
            'layer': ['district', 'locality'],
          }))
            .where((f) => f['properties']['osm_key'] == 'place')
            .firstOrNull;
    final at = part == null ? centre : (_lat(part), _lng(part));
    final found = (await find(name, at, {
      // Look around the area first, not all over the city.
      if (part != null) ...{'zoom': '15', 'location_bias_scale': '0.1'},
    }))
        .where((f) => !const {'railway', 'highway', 'landuse', 'boundary'}
            .contains(f['properties']['osm_key']))
        .toList();
    if (part != null) {
      found.sort((a, b) => from(at, a).compareTo(from(at, b)));
    }
    final best = found.firstOrNull;
    // Another branch across town is not the one that was named.
    if (best != null && (part == null || from(at, best) < 5000)) {
      final p = best['properties'] as Map;
      final tag = '${p['osm_key']}:${p['osm_value']}';
      final known =
          _kinds.entries.where((e) => e.value.contains(tag)).firstOrNull?.key;
      return parsePhoton({
        'features': [best]
      }, known ?? kind, near)
          .firstOrNull;
    }
    if (part == null) return null;
    return PlaceModel(
      id: 'rough_${'$name ${near.name}'.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_')}',
      name: name,
      category: kind,
      city: near.name,
      address: '${part['properties']['name']}',
      latitude: at.$1,
      longitude: at.$2,
      priceLevel: '',
      rating: 0,
    );
  }

  /// Everything worth showing in [city], best mix first, or only its [sights]. Fails only when no source answered at all, and calls
  /// [onGap] when some did not.
  Future<List<PlaceModel>> load(City city,
      {bool sights = false, void Function()? onGap}) async {
    Object? failure;
    var answered = false;
    Future<List<PlaceModel>> attempt(Future<List<PlaceModel>> work) async {
      try {
        final places = await work;
        answered = true;
        return places;
      } catch (e) {
        failure = e;
        onGap?.call();
        return const [];
      }
    }

    final results = await Future.wait([
      attempt(_sights(city)),
      for (final (i, MapEntry(key: kind, value: tags))
          in _kinds.entries.where((_) => !sights).indexed)
        // All at once is too many questions for the free map.
        attempt(Future<void>.delayed(pause * i * 0.3)
            .then((_) => _nearby(city, kind, tags))),
    ]);
    if (!answered) throw failure!;
    return mixPlaces(results);
  }

  Future<List<PlaceModel>> _nearby(
      City city, String kind, List<String> tags) async {
    final data = await _get(Uri.https('photon.komoot.io', '/reverse', {
      // About a kilometre of blur: the exact position is nobody's business.
      'lat': city.latitude.toStringAsFixed(2),
      'lon': city.longitude.toStringAsFixed(2),
      'radius': kind == 'experience' ? '12' : '6',
      'limit': '40',
      'lang': 'en',
      'osm_tag': tags,
    }));
    return parsePhoton(data, kind, city);
  }

  Future<List<PlaceModel>> _sights(City city) async {
    final data = await _get(Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      'generator': 'geosearch',
      'ggscoord': '${city.latitude.toStringAsFixed(2)}|'
          '${city.longitude.toStringAsFixed(2)}',
      'ggsradius': '10000',
      'ggslimit': '50',
      'prop': 'pageimages|coordinates|description|info',
      'piprop': 'thumbnail',
      'pithumbsize': '640',
      'pilimit': '50',
      'colimit': '50',
    }));
    return parseWikipedia(data, city);
  }
}

double _lat(Map<dynamic, dynamic> f) =>
    (f['geometry']['coordinates'][1] as num).toDouble();
double _lng(Map<dynamic, dynamic> f) =>
    (f['geometry']['coordinates'][0] as num).toDouble();

const _commonWords = {
  'the', 'cafe', 'caf\u00e9', 'coffee', 'restaurant', 'hotel', 'house', //
  'bar', 'shop', 'and', 'park', 'temple', 'beach', 'bakery', 'roasters',
};

/// Whether the map's [found] is the [wanted] place, spelled a little
/// differently perhaps. "Blue Cafe" is not "Red Cafe".
bool sameName(String wanted, String found) {
  Set<String> words(String text) => text
      .toLowerCase()
      .replaceAll(RegExp("['\u2019]"), '')
      .split(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true))
      .where((w) => w.isNotEmpty)
      .toSet();
  final want = words(wanted);
  final own = want.difference(_commonWords);
  final needed = own.isEmpty ? want : own;
  final has = words(found);
  final joined = has.join();
  final hits = needed
      .where((w) => has.contains(w) || w.length > 3 && joined.contains(w));
  return needed.isNotEmpty && hits.length * 3 >= needed.length * 2;
}

/// The full name of a city someone typed, such as "hyd".
String cityName(String typed) {
  final text = typed.trim();
  return _nicknames[text.toLowerCase()] ??
      cityIn(text) ??
      text
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1))
          .join(' ');
}

List<City> parseCities(dynamic data) {
  final seen = <String>{};
  return [
    for (final f in (data['features'] as List? ?? const []))
      if (f['properties'] case final Map<dynamic, dynamic> p
          when (p['name'] ?? '') != '')
        if (seen.add('${p['name']}|${p['state']}|${p['country']}'))
          City(
            p['name'] as String,
            [p['state'], if (p['countrycode'] != 'IN') p['country']]
                .where((s) => s != null && s != p['name'])
                .join(', '),
            (f['geometry']['coordinates'][1] as num).toDouble(),
            (f['geometry']['coordinates'][0] as num).toDouble(),
          ),
  ];
}

/// The city most of these addresses belong to.
City? cityOfAddresses(dynamic data) {
  final votes = <(String, String), int>{};
  for (final f in (data['features'] as List? ?? const [])) {
    final p = f['properties'] as Map;
    // Some big cities only appear as their district.
    final name = '${p['city'] ?? p['county'] ?? ''}'
        .replaceFirst(RegExp(r' (Urban )?(District|Mandal|Taluk)$'), '');
    if (name.isEmpty) continue;
    final key = (name, '${p['state'] ?? ''}');
    votes[key] = (votes[key] ?? 0) + 1;
  }
  if (votes.isEmpty) return null;
  final (name, region) =
      votes.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  return City(name, region, 0, 0);
}

String _tidy(String text) => text
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s,.-]+|[\s,.-]+$'), '');

final _budget = RegExp(
  r'\b(mess|tiffins?|canteen|dhaba|stall|snacks?|juice|chai|tea|bakery|udupi|darshini|lodge|hostel|dormitory|guest house|homestay|bazaa?r|market)\b',
  caseSensitive: false,
);
final _upmarket = RegExp(
  r'\b(taj|grand|palace|resort|spa|luxury|marriott|novotel|hyatt|radisson|itc|leela|oberoi|hilton|sheraton|westin|marasa|fortune|barbeque|lounge|fine dine)\b',
  caseSensitive: false,
);

/// A rough price band from the type of place and its name. The map data has no
/// real prices, so the app always calls these estimates. Empty when even a
/// guess would be unfair.
String estimatePrice(String kind, String type, String name) {
  if (kind == 'experience') {
    return switch (type) {
      'park' || 'viewpoint' => 'Free',
      'museum' || 'zoo' => '\u20b9',
      'theme_park' => '\u20b9\u20b9\u20b9',
      _ => '',
    };
  }
  final usual = switch (type) {
    'fast_food' || 'food_court' || 'ice_cream' || 'bakery' => 1,
    'marketplace' || 'supermarket' || 'books' => 1,
    'hostel' || 'guest_house' => 1,
    _ => 2,
  };
  final band = _upmarket.hasMatch(name)
      ? 3
      : _budget.hasMatch(name)
          ? 1
          : usual;
  return '\u20b9' * band;
}

List<PlaceModel> parsePhoton(dynamic data, String kind, City city) => [
      for (final f in (data['features'] as List? ?? const []))
        if (f['properties'] case final Map<dynamic, dynamic> p
            when _tidy('${p['name'] ?? ''}').length > 2)
          PlaceModel(
            id: 'osm_${p['osm_type']}${p['osm_id']}',
            name: _tidy(p['name'] as String),
            category: kind,
            city: city.name,
            address: {
              _tidy('${p['street'] ?? ''}'),
              _tidy('${p['district'] ?? p['locality'] ?? ''}'),
              _tidy('${p['city'] ?? city.name}'),
            }.where((s) => s.isNotEmpty).join(', '),
            latitude: (f['geometry']['coordinates'][1] as num).toDouble(),
            longitude: (f['geometry']['coordinates'][0] as num).toDouble(),
            priceLevel:
                estimatePrice(kind, '${p['osm_value'] ?? ''}', '${p['name']}'),
            rating: 0,
          ),
    ];

/// Pages near a city that are not somewhere to go.
final _notAPlace = RegExp(
  r'constituency|capital|district|city|town\b|neighbou?rhood|suburb|village|locality|'
  r'school|college|universit|institut|hospital|railway|metro station|bus |'
  r'airport|company|agency|authority|commission|office|headquarters|court\b|'
  r'state of|presidency|siege|battle|war\b|festival|newspaper|channel|people|'
  r'politician|bank\b|road|route|river\b|region\b|language|organi[sz]ation|constitutional|division|establishment|'
  r'protests?|movement|riots?|attacks?|bombings?|assassination|disaster|'
  r'accident|pollution|election|massacre|\b(18|19|20)\d\d\b',
  caseSensitive: false,
);

/// The best known first: famous places have long articles.
List<PlaceModel> parseWikipedia(dynamic data, City city) => [
      for (final p in [...(data['query']?['pages'] as List? ?? const [])]..sort(
          (a, b) =>
              ((b['length'] ?? 0) as int).compareTo((a['length'] ?? 0) as int)))
        if (p['thumbnail'] != null &&
            p['coordinates'] != null &&
            p['description'] != null &&
            p['title'] != city.name &&
            // "Temple town" is worth a visit even though it is a town.
            (!_notAPlace.hasMatch('${p['title']} ${p['description']}'
                    .replaceAll(RegExp(r' in .*$'), '')) ||
                '${p['description']}'.startsWith('Temple')))
          PlaceModel(
            id: 'wiki_${p['pageid']}',
            name: (p['title'] as String)
                .replaceFirst(RegExp(r',.*$| \(.*\)$'), ''),
            category:
                RegExp(r'\b(restaurant|caf[eé]|eatery)\b', caseSensitive: false)
                        .hasMatch('${p['title']} ${p['description']}')
                    ? 'food'
                    : 'experience',
            city: city.name,
            address: p['description'] as String,
            latitude: (p['coordinates'][0]['lat'] as num).toDouble(),
            longitude: (p['coordinates'][0]['lon'] as num).toDouble(),
            priceLevel: '',
            rating: 0,
            imageUrl: p['thumbnail']['source'] as String,
          ),
    ];

/// One from each list in turn, so no single kind fills the first screen.
List<PlaceModel> mixPlaces(List<List<PlaceModel>> lists) {
  final seen = <String>{};
  final mixed = <PlaceModel>[];
  final longest = lists.fold(0, (n, l) => l.length > n ? l.length : n);
  for (var i = 0; i < longest; i++) {
    for (final list in lists) {
      if (i >= list.length) continue;
      final key = list[i]
          .name
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
      if (seen.add(key)) mixed.add(list[i]);
    }
  }
  return mixed;
}

Map<String, dynamic> placeToJson(PlaceModel p) => {
      'id': p.id, 'name': p.name, 'category': p.category, 'city': p.city, //
      'address': p.address, 'lat': p.latitude, 'lng': p.longitude,
      'image': p.imageUrl, 'price': p.priceLevel,
    };

PlaceModel placeFromJson(Map<dynamic, dynamic> j) => PlaceModel(
      id: j['id'] as String,
      name: j['name'] as String,
      category: j['category'] as String,
      city: j['city'] as String,
      address: j['address'] as String,
      latitude: (j['lat'] as num).toDouble(),
      longitude: (j['lng'] as num).toDouble(),
      imageUrl: j['image'] as String,
      priceLevel: j['price'] as String? ?? '',
      rating: 0,
    );
