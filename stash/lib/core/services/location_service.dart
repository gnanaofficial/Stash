import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'place_finder.dart';

/// Where the phone is now, or null without permission or signal.
Future<Position?> currentPosition() async {
  try {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    try {
      // Asking Android directly avoids Google's "Location Accuracy" pop-up.
      // High accuracy turns GPS on; lower ones can keep returning an old city.
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        forceAndroidLocationManager: true,
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Indoors without a signal: an older position beats none.
      return await Geolocator.getLastKnownPosition();
    }
  } catch (_) {
    return null;
  }
}

/// The current position with a readable name.
Future<FoundPlace?> currentPlace() async {
  final at = await currentPosition();
  if (at == null) return null;
  var name = 'My location';
  try {
    final p =
        (await placemarkFromCoordinates(at.latitude, at.longitude)).firstOrNull;
    final parts = {p?.subLocality ?? '', p?.locality ?? ''}
      ..removeWhere((part) => part.isEmpty);
    if (parts.isNotEmpty) name = parts.join(', ');
  } catch (_) {} // the coordinates are still right without a name
  return FoundPlace(name, at.latitude, at.longitude);
}

/// City and state from the phone's own address lookup.
Future<(String, String)?> cityNameAt(double latitude, double longitude) async {
  final marks = await placemarkFromCoordinates(latitude, longitude)
      .timeout(const Duration(seconds: 8));
  for (final mark in marks) {
    final name = mark.locality ?? '';
    if (name.isNotEmpty) return (name, mark.administrativeArea ?? '');
  }
  return null;
}
