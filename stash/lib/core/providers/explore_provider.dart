import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:hive/hive.dart';
import '../models/place.dart';
import '../services/city_places.dart';
import '../services/location_service.dart';
import '../services/place_finder.dart';

class ExploreState {
  final City? city;
  final List<PlaceModel> places;
  final bool loading;
  final bool failed;

  /// The phone would not say where it is.
  final bool noLocation;

  const ExploreState({
    this.city,
    this.places = const [],
    this.loading = false,
    this.failed = false,
    this.noLocation = false,
  });
}

typedef Locate = Future<(double, double)?> Function();

final cityPlacesProvider = Provider((_) => CityPlaces(nameCity: cityNameAt));
final locateProvider = Provider<Locate>((_) => () async {
      final at = await currentPosition();
      return at == null ? null : (at.latitude, at.longitude);
    });

/// Where a city or region is, by name.
final findCityProvider = Provider((ref) => (String name) async {
      final known =
          popularCities.where((c) => c.name == cityName(name)).firstOrNull;
      if (known != null) return known;
      try {
        final at = await ref.read(geocoderProvider)(cityName(name));
        if (at != null) return City(cityName(name), '', at.$1, at.$2);
      } catch (_) {} // no address service on this phone: ask online instead
      return (await ref.read(cityPlacesProvider).search(name)).firstOrNull;
    });
final exploreProvider =
    NotifierProvider<ExploreNotifier, ExploreState>(ExploreNotifier.new);

final cityStoreProvider = Provider(CityStore.new);

/// Places of the cities looked at last, kept on the phone for a week.
class CityStore {
  final Ref _ref;
  CityStore(this._ref);

  static const _fresh = Duration(days: 7);
  static const _keep = 8;
  Box<dynamic> get _app => Hive.box<dynamic>('app');

  // 3: earlier lists could miss whole kinds after a busy moment.
  String _key(City city) => 'explore/3/${city.latitude.toStringAsFixed(2)},'
      '${city.longitude.toStringAsFixed(2)}';

  (List<PlaceModel>, {bool fresh}) kept(City city) {
    final cached = _app.get(_key(city));
    if (cached is! Map) return (const [], fresh: false);
    final places = [
      for (final p in jsonDecode(cached['places'] as String) as List)
        placeFromJson(p as Map),
    ];
    final age = DateTime.now().difference(cached['at'] as DateTime);
    return (places, fresh: age < _fresh && places.isNotEmpty);
  }

  Future<List<PlaceModel>> load(City city) async {
    var complete = true;
    final places = await _ref
        .read(cityPlacesProvider)
        .load(city, onGap: () => complete = false);
    if (places.isNotEmpty && complete) await _remember(_key(city), places);
    return places;
  }

  /// Just the sights, which come quickly and reliably from Wikipedia.
  Future<List<PlaceModel>> sights(City city) async {
    final (places, :fresh) = kept(city);
    if (fresh) return places;
    return _ref.read(cityPlacesProvider).load(city, sights: true);
  }

  Future<void> _remember(String key, List<PlaceModel> places) async {
    await _app.put(key, {
      'at': DateTime.now(),
      'places': jsonEncode([for (final p in places) placeToJson(p)]),
    });
    final all = _app.keys.where((k) => '$k'.startsWith('explore/')).toList()
      ..sort((a, b) => ((_app.get(b) as Map)['at'] as DateTime)
          .compareTo((_app.get(a) as Map)['at'] as DateTime));
    await _app.deleteAll(all.skip(_keep).toList());
  }
}

class ExploreNotifier extends Notifier<ExploreState> {
  Box<dynamic> get _app => Hive.box<dynamic>('app');
  CityPlaces get _source => ref.read(cityPlacesProvider);
  int _request = 0;

  @override
  ExploreState build() {
    final saved = _app.get('exploreCity');
    Future.microtask(_start);
    return ExploreState(
      city: saved is Map ? City.fromJson(saved) : null,
      loading: true,
    );
  }

  Future<void> _start() async {
    final city = state.city;
    if (city != null) await choose(city);
    if (city == null || city.auto) await useMyLocation(quiet: city != null);
  }

  /// Follows the phone. [quiet] keeps the current city when that fails.
  Future<void> useMyLocation({bool quiet = false}) async {
    final request = quiet ? _request : ++_request;
    if (!quiet) {
      state =
          ExploreState(city: state.city, places: state.places, loading: true);
    }
    City? found;
    try {
      final at = await ref.read(locateProvider)();
      if (at != null) found = await _source.cityAt(at.$1, at.$2);
    } catch (e) {
      debugPrint('[Explore] $e');
    }
    if (request != _request) return; // the user picked a city meanwhile
    if (found == null) {
      if (!quiet) {
        state = ExploreState(
            city: state.city, places: state.places, noLocation: true);
      }
      return;
    }
    final now = state.city;
    if (quiet &&
        now != null &&
        Geolocator.distanceBetween(
                now.latitude, now.longitude, found.latitude, found.longitude) <
            3000) {
      return;
    }
    await choose(found);
  }

  Future<void> retry() =>
      state.city == null ? useMyLocation() : choose(state.city!, force: true);

  Future<void> choose(City city, {bool force = false}) async {
    final request = ++_request;
    await _app.put('exploreCity', city.toJson());
    final store = ref.read(cityStoreProvider);
    final (places, :fresh) = store.kept(city);
    if (request != _request) return;
    if (!force && fresh) {
      state = ExploreState(city: city, places: places);
      return;
    }
    state = ExploreState(city: city, places: places, loading: true);
    try {
      final loaded = await store.load(city);
      if (request != _request) return;
      state = ExploreState(city: city, places: loaded);
    } catch (e) {
      debugPrint('[Explore] $e');
      if (request != _request) return;
      // Old places are better than none.
      state = ExploreState(city: city, places: places, failed: places.isEmpty);
    }
  }
}
