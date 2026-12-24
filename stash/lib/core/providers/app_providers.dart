import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/collection.dart';
import '../models/place.dart';
import '../models/resource.dart';
import '../services/auto_file.dart';
import 'places_provider.dart';

class CollectionsNotifier extends Notifier<List<CollectionModel>> {
  Box<CollectionModel> get _box => Hive.box<CollectionModel>('collections');

  @override
  List<CollectionModel> build() {
    if (_box.isEmpty) {
      for (final col in defaultCollections) {
        _box.put(col.id, col);
      }
    }
    return _box.values.toList();
  }

  Future<void> addCollection(CollectionModel collection) async {
    await _box.put(collection.id, collection);
    state = _box.values.toList();
  }

  /// Returns the id of the catch-all collection, creating it if needed.
  Future<String> ensureUnsorted() async {
    if (!_box.containsKey(unsortedId)) {
      await addCollection(CollectionModel(
        id: unsortedId,
        name: 'Unsorted',
        emoji: 'icon_0',
        colorIndex: 0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        description: 'Items waiting for a collection',
      ));
    }
    return unsortedId;
  }

  /// The [ids] that can be used, creating missing site collections. One the
  /// user deleted is not brought back.
  Future<List<String>> ensureAll(List<String> ids) async {
    final usable = <String>[];
    for (final id in ids) {
      if (!_box.containsKey(id)) {
        if (!siteCollectionIds.contains(id) ||
            _app?.get('removed/$id') == true) {
          continue;
        }
        await addCollection(defaultCollections.firstWhere((c) => c.id == id));
      }
      usable.add(id);
    }
    return usable;
  }

  Box<dynamic>? get _app =>
      Hive.isBoxOpen('app') ? Hive.box<dynamic>('app') : null;

  /// Items that were only in this collection move to Unsorted.
  Future<void> deleteCollection(String id) async {
    final resBox = Hive.box<ResourceModel>('resources');
    for (final r in resBox.values.toList()) {
      if (!r.collectionIds.contains(id) && r.collectionId != id) continue;
      final left = r.collectionIds.where((c) => c != id).toList();
      if (left.isEmpty) left.add(await ensureUnsorted());
      r
        ..collectionIds = left
        ..collectionId = left.first;
      await r.save();
    }
    await _box.delete(id);
    if (siteCollectionIds.contains(id)) await _app?.put('removed/$id', true);
    state = _box.values.toList();
    ref.invalidate(resourcesProvider);
  }
}

final collectionsProvider =
    NotifierProvider<CollectionsNotifier, List<CollectionModel>>(
        CollectionsNotifier.new);

class ResourcesNotifier extends Notifier<List<ResourceModel>> {
  Box<ResourceModel> get _box => Hive.box<ResourceModel>('resources');

  @override
  List<ResourceModel> build() => _newestFirst();

  /// Hive orders by id, which is random, so sort by when items were saved.
  List<ResourceModel> _newestFirst() =>
      _box.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> addResource(ResourceModel resource) async {
    await _box.put(resource.id, resource);
    state = _newestFirst();
  }

  /// Also takes the places that came with it; they are returned for Undo.
  Future<List<PlaceModel>> deleteResource(String id) async {
    final places = Hive.isBoxOpen('places')
        ? ref.read(placesProvider.notifier).removeFrom(id)
        : const <PlaceModel>[];
    await _box.delete(id);
    state = _newestFirst();
    return places;
  }

  Future<void> toggleFavorite(String id) async {
    final res = _box.get(id);
    if (res != null) {
      res.isFavorite = !res.isFavorite;
      await res.save();
      state = _newestFirst();
    }
  }

  /// Add resource to an additional collection without duplicating
  Future<void> linkToCollection(String resourceId, String collectionId) async {
    final res = _box.get(resourceId);
    if (res != null && !res.collectionIds.contains(collectionId)) {
      res.collectionIds.add(collectionId);
      await res.save();
      state = _newestFirst();
    }
  }

  /// Put a resource in exactly one collection and mark it sorted.
  Future<void> moveToCollection(String resourceId, String collectionId) async {
    final res = _box.get(resourceId);
    if (res == null) return;
    res
      ..collectionId = collectionId
      ..collectionIds = [collectionId]
      ..processingState = 'organized';
    await addResource(res);
  }

  /// Remove resource from a collection
  Future<void> unlinkFromCollection(
      String resourceId, String collectionId) async {
    final res = _box.get(resourceId);
    if (res != null && res.collectionIds.contains(collectionId)) {
      res.collectionIds.remove(collectionId);
      if (res.collectionIds.isEmpty) {
        await _box.delete(resourceId);
      } else {
        res.collectionId = res.collectionIds.first;
        await res.save();
      }
      state = _newestFirst();
    }
  }

  List<ResourceModel> forCollection(String collectionId) {
    return state.where((r) => r.collectionIds.contains(collectionId)).toList();
  }

  List<ResourceModel> search(String query) {
    final q = query.toLowerCase();
    return state.where((r) {
      return r.title.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q) ||
          r.url.toLowerCase().contains(q) ||
          r.notes.toLowerCase().contains(q) ||
          (r.locationName != null &&
              r.locationName!.toLowerCase().contains(q)) ||
          r.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();
  }

  List<ResourceModel> get recent => state.take(20).toList();
}

final resourcesProvider =
    NotifierProvider<ResourcesNotifier, List<ResourceModel>>(
        ResourcesNotifier.new);
