import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'app_theme.dart';

/// A small still map with numbered pins, for lists and plans.
class PlacesMap extends StatefulWidget {
  /// The number on the pin and where it goes.
  final Map<int, LatLng> pins;

  /// Joins the pins in order.
  final bool route;

  const PlacesMap({super.key, required this.pins, this.route = false});

  @override
  State<PlacesMap> createState() => _PlacesMapState();
}

class _PlacesMapState extends State<PlacesMap> {
  final _map = MapController();

  CameraFit get _fit => CameraFit.coordinates(
        coordinates: widget.pins.values.toList(),
        padding: const EdgeInsets.fromLTRB(40, 40, 40, 36),
        maxZoom: 14,
      );

  @override
  void didUpdateWidget(PlacesMap old) {
    super.didUpdateWidget(old);
    if (widget.pins.length == old.pins.length || old.pins.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _map.fitCamera(_fit);
    });
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: SizedBox(
        height: 190,
        child: widget.pins.isEmpty
            ? const ColoredBox(color: AppColors.sunken)
            : ExcludeSemantics(
                child: FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    backgroundColor: AppColors.sunken,
                    initialCameraFit: _fit,
                    // Still, so it never catches a finger that is scrolling.
                    interactionOptions:
                        const InteractionOptions(flags: InteractiveFlag.none),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.stash.stash',
                      errorTileCallback: (_, __, ___) {},
                    ),
                    if (widget.route && widget.pins.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: widget.pins.values.toList(),
                            color: AppColors.ink,
                            strokeWidth: 3,
                            pattern: const StrokePattern.dotted(),
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        for (final MapEntry(key: number, value: at)
                            in widget.pins.entries)
                          Marker(
                            point: at,
                            width: 32,
                            height: 32,
                            child: NumberDot(number),
                          ),
                      ],
                    ),
                    // Credit is a condition of using OpenStreetMap.
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        color: const Color(0xB3FFFFFF),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        child: Text(
                          '\u00a9 OpenStreetMap',
                          textScaler: TextScaler.noScaling,
                          style: AppText.label.copyWith(fontSize: 11),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// The same number on the map and in the list beside it.
class NumberDot extends StatelessWidget {
  final int number;
  final bool faded;
  const NumberDot(this.number, {super.key, this.faded = false});

  @override
  Widget build(BuildContext context) => Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: faded ? AppColors.sunken : AppColors.lime,
          shape: BoxShape.circle,
          border: faded ? null : Border.all(color: AppColors.ink, width: 2),
        ),
        child: Text(
          '$number',
          textScaler: TextScaler.noScaling,
          style: AppText.bodyStrong.copyWith(
            fontSize: 14,
            color: faded ? AppColors.inkMuted : AppColors.ink,
          ),
        ),
      );
}
