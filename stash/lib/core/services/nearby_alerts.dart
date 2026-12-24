import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/place.dart';
import '../models/resource.dart';
import 'map_spots.dart';
import 'place_finder.dart';
import 'prefs.dart';

enum AlertsAnswer { on, noNotices, noLocation, failed }

final nearbyAlertsProvider = Provider((_) => NearbyAlerts());

/// Buzzes when the user comes near a saved place, even with Stash closed.
/// Android does the watching; see NearbyAlerts.kt.
class NearbyAlerts {
  static const _phone = MethodChannel('stash/nearby');

  bool get supported => Platform.isAndroid;
  String? _watched;

  /// Asks for what it needs, one question at a time. Call only after telling
  /// the user why.
  Future<AlertsAnswer> turnOn(
      List<ResourceModel> items, List<PlaceModel> places) async {
    if (!await Permission.notification.request().isGranted) {
      return AlertsAnswer.noNotices;
    }
    // Android only offers "all the time" once "while using" was allowed.
    if (!await Permission.locationWhenInUse.request().isGranted ||
        !await Permission.locationAlways.request().isGranted) {
      return AlertsAnswer.noLocation;
    }
    await Prefs.set(Prefs.nearbyAlerts, true);
    _watched = null;
    if (await refresh(items, places)) return AlertsAnswer.on;
    await Prefs.set(Prefs.nearbyAlerts, false);
    return AlertsAnswer.failed;
  }

  Future<void> turnOff() async {
    await Prefs.set(Prefs.nearbyAlerts, false);
    await _watch('[]');
  }

  /// Brings the watched places up to date. Cheap when nothing changed.
  Future<bool> refresh(
      List<ResourceModel> items, List<PlaceModel> places) async {
    if (!supported || !Prefs.isOn(Prefs.nearbyAlerts)) return false;
    try {
      // Taken back in the phone's settings: show the switch as off, too.
      if (!await Permission.locationAlways.isGranted) {
        await turnOff();
        return false;
      }
      final at = await Geolocator.getLastKnownPosition();
      return await _watch(jsonEncode(alertSpots(items, places,
          me: at == null ? null : LatLng(at.latitude, at.longitude))));
    } catch (_) {
      return false;
    }
  }

  Future<bool> _watch(String spots) async {
    if (spots == _watched) return true;
    final ok = await _phone.invokeMethod<bool>('watch', spots) ?? false;
    _watched = ok ? spots : null;
    return ok;
  }

  /// Calls [open] with the id of the place whose alert was tapped.
  Future<void> onOpened(void Function(String id) open) async {
    if (!supported) return;
    _phone.setMethodCallHandler((call) async {
      if (call.method == 'open') open(call.arguments as String);
    });
    final id = await _phone.invokeMethod<String>('opened');
    if (id != null) open(id);
  }
}

/// The places worth an alert, nearest first: saved, not visited yet, and with
/// an exact position. Android watches at most 100 per app.
List<Map<String, Object>> alertSpots(
    List<ResourceModel> items, List<PlaceModel> places,
    {LatLng? me}) {
  final titles = {for (final r in items) r.id: r.title};
  final spots = buildSpots(items, places)
      .where((s) => s.place == null
          ? !isJustACity(s.name)
          : !s.place!.isVisited && !s.place!.isRough)
      .toList();
  if (me != null) {
    spots.sort((a, b) => a.distanceFrom(me)!.compareTo(b.distanceFrom(me)!));
  }
  return [
    for (final s in spots.take(95))
      {
        'id': s.place?.id ?? s.items.first.id,
        'name': s.place?.name ?? s.name.split(',').first,
        'lat': s.at.latitude,
        'lng': s.at.longitude,
        'from': s.items.firstOrNull?.title ??
            s.place?.linkedResourceIds
                .map((id) => titles[id])
                .nonNulls
                .firstOrNull ??
            '',
      },
  ];
}
