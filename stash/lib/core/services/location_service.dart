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
      // Asking Android directly at normal accuracy avoids Google's
      // "Location Accuracy" pop-up; a map of places needs no better.
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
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
