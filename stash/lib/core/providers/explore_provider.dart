import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:hive/hive.dart';
import '../models/place.dart';
import '../services/city_places.dart';
import '../services/location_service.dart';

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
final exploreProvider =
    NotifierProvider<ExploreNotifier, ExploreState>(ExploreNotifier.new);

class ExploreNotifier extends Notifier<ExploreState> {
  static const _fresh = Duration(days: 7);
  static const _keep = 8;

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
    final key = 'explore/2/${city.latitude.toStringAsFixed(2)},'
        '${city.longitude.toStringAsFixed(2)}';
    final cached = _app.get(key);
    var places = const <PlaceModel>[];
    if (cached is Map) {
      places = [
        for (final p in jsonDecode(cached['places'] as String) as List)
          placeFromJson(p as Map),
      ];
      final age = DateTime.now().difference(cached['at'] as DateTime);
      if (!force && age < _fresh && places.isNotEmpty) {
        if (request == _request) {
          state = ExploreState(city: city, places: places);
        }
        return;
      }
    }
    if (request != _request) return;
    state = ExploreState(city: city, places: places, loading: true);
    try {
      final loaded = await _source.load(city);
      if (loaded.isNotEmpty) await _remember(key, loaded);
      if (request != _request) return;
      state = ExploreState(city: city, places: loaded);
    } catch (e) {
      debugPrint('[Explore] $e');
      if (request != _request) return;
      // Old places are better than none.
      state = ExploreState(city: city, places: places, failed: places.isEmpty);
    }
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
