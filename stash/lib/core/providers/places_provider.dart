import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/place.dart';

final placesProvider = NotifierProvider<PlacesNotifier, List<PlaceModel>>(
  PlacesNotifier.new,
);

class PlacesNotifier extends Notifier<List<PlaceModel>> {
  Box<PlaceModel> get _box => Hive.box<PlaceModel>('places');

  @override
  List<PlaceModel> build() {
    // Earlier versions filled this with four sample places that had made-up
    // ratings. Drop the ones the user never touched.
    for (final sample in defaultCuratedPlaces) {
      final mine = _box.get(sample.id);
      if (mine != null &&
          mine.isSaved == sample.isSaved &&
          !mine.isVisited &&
          mine.linkedResourceIds.isEmpty) {
        _box.delete(sample.id);
      }
    }
    return _box.values.toList();
  }

  /// Keeps a place found in Explore, so it can be saved, visited and linked.
  void remember(PlaceModel place) {
    if (_box.containsKey(place.id)) return;
    _box.put(place.id, place);
    _reload();
  }

  void _reload() => state = _box.values.toList();

  void toggleSaved(String id) {
    final place = _box.get(id);
    if (place == null) return;
    place.isSaved = !place.isSaved;
    place.save();
    _reload();
  }

  void markVisited(String id) {
    final place = _box.get(id);
    if (place == null) return;
    place.isVisited = true;
    place.save();
    _reload();
  }

  void updateNotes(String id, String notes) {
    final place = _box.get(id);
    if (place == null) return;
    place.notes = notes;
    place.save();
    _reload();
  }

  void linkResource(String placeId, String resourceId) {
    final place = _box.get(placeId);
    if (place == null) return;
    if (!place.linkedResourceIds.contains(resourceId)) {
      place.linkedResourceIds = [...place.linkedResourceIds, resourceId];
      place.save();
      _reload();
    }
  }

  void unlinkResource(String placeId, String resourceId) {
    final place = _box.get(placeId);
    if (place == null) return;
    place.linkedResourceIds =
        place.linkedResourceIds.where((id) => id != resourceId).toList();
    place.save();
    _reload();
  }

  List<PlaceModel> get saved => state.where((p) => p.isSaved).toList();

  List<PlaceModel> forCity(String city) =>
      state.where((p) => p.city.toLowerCase() == city.toLowerCase()).toList();

  List<PlaceModel> forCategory(String category) => state
      .where((p) => p.category.toLowerCase() == category.toLowerCase())
      .toList();
}
