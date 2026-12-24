import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:latlong2/latlong.dart';
import '../models/place.dart';
import '../models/resource.dart';

/// One point on the map with everything saved there.
class MapSpot {
  final String name;
  final LatLng at;
  final List<ResourceModel> items = [];
  final PlaceModel? place;

  MapSpot(this.name, this.at, {this.place});

  int get count => items.length + (place == null ? 0 : 1);

  /// In metres, or null when the phone's position is unknown.
  double? distanceFrom(LatLng? me) => me == null
      ? null
      : Geolocator.distanceBetween(
          me.latitude, me.longitude, at.latitude, at.longitude);
}

/// Every saved place, and saved links grouped within about 100 metres.
List<MapSpot> buildSpots(List<ResourceModel> items, List<PlaceModel> places) {
  String key(double lat, double lng) =>
      '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';
  // Never grouped with each other: neighbours on one street are all shown.
  final spots = [
    for (final p in places)
      if (p.isSaved) MapSpot(p.name, LatLng(p.latitude, p.longitude), place: p),
  ];
  final near = <String, MapSpot>{
    for (final s in spots) key(s.at.latitude, s.at.longitude): s,
  };
  for (final r in items) {
    final (lat, lng) = (r.latitude, r.longitude);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
      continue;
    }
    near
        .putIfAbsent(key(lat, lng), () {
          final spot =
              MapSpot(r.locationName ?? 'Saved place', LatLng(lat, lng));
          spots.add(spot);
          return spot;
        })
        .items
        .add(r);
  }
  return spots;
}

String distanceLabel(double metres) => metres < 950
    ? '${(metres / 50).ceil() * 50} m away'
    : metres < 9950
        ? '${(metres / 1000).toStringAsFixed(1)} km away'
        : '${(metres / 1000).round()} km away';
