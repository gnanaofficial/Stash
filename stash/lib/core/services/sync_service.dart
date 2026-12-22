import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../models/collection.dart';
import '../models/resource.dart';
import '../providers/app_providers.dart';
import 'supabase_service.dart';

typedef CloudRow = Map<String, dynamic>;

/// The cloud side of sync. Tests use an in-memory one.
abstract class CloudStore {
  String? get userId;
  Future<List<CloudRow>> fetchAll(String table);
  Future<void> upsert(String table, List<CloudRow> rows);
  Future<void> delete(String table, List<String> ids);
}

class SupabaseStore implements CloudStore {
  static const _page = 1000;

  @override
  String? get userId => SupabaseService.instance.currentUser?.id;

  @override
  Future<List<CloudRow>> fetchAll(String table) async {
    final rows = <CloudRow>[];
    while (true) {
      final page = await SupabaseService.instance.client!
          .from(table)
          .select()
          .order('id')
          .range(rows.length, rows.length + _page - 1);
      rows.addAll(page);
      if (page.length < _page) return rows;
    }
  }

  @override
  Future<void> upsert(String table, List<CloudRow> rows) =>
      SupabaseService.instance.client!
          .from(table)
          .upsert(rows, onConflict: 'user_id,id');

  @override
  Future<void> delete(String table, List<String> ids) =>
      SupabaseService.instance.client!.from(table).delete().inFilter('id', ids);
}

CloudRow collectionToRow(CollectionModel c) => {
      'id': c.id,
      'name': c.name,
      'emoji': c.emoji,
      'color_index': c.colorIndex,
      'description': c.description,
      'tags': c.tags,
      'created_at': c.createdAt.toUtc().toIso8601String(),
      'updated_at': c.updatedAt.toUtc().toIso8601String(),
    };

CollectionModel collectionFromRow(CloudRow r) => CollectionModel(
      id: r['id'] as String,
      name: r['name'] as String,
      emoji: r['emoji'] as String,
      colorIndex: r['color_index'] as int,
      description: r['description'] as String,
      tags: (r['tags'] as List).cast<String>().toList(),
      createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
      updatedAt: DateTime.parse(r['updated_at'] as String).toLocal(),
    );

CloudRow resourceToRow(ResourceModel r) => {
      'id': r.id,
      'collection_id': r.collectionId,
      'collection_ids': r.collectionIds,
      'url': r.url,
      'title': r.title,
      'description': r.description,
      'thumbnail_url': r.thumbnailUrl,
      'type': r.type.name,
      'source': r.source,
      'notes': r.notes,
      'tags': r.tags,
      'latitude': r.latitude,
      'longitude': r.longitude,
      'location_name': r.locationName,
      'is_favorite': r.isFavorite,
      'processing_state': r.processingState,
      'created_at': r.createdAt.toUtc().toIso8601String(),
    };

ResourceModel resourceFromRow(CloudRow r) => ResourceModel(
      id: r['id'] as String,
      collectionId: r['collection_id'] as String,
      collectionIds: (r['collection_ids'] as List).cast<String>().toList(),
      url: r['url'] as String,
      title: r['title'] as String,
      description: r['description'] as String,
      thumbnailUrl: r['thumbnail_url'] as String,
      type: ResourceType.values.asNameMap()[r['type']] ?? ResourceType.link,
      source: r['source'] as String,
      notes: r['notes'] as String,
      tags: (r['tags'] as List).cast<String>().toList(),
      latitude: (r['latitude'] as num?)?.toDouble(),
      longitude: (r['longitude'] as num?)?.toDouble(),
      locationName: r['location_name'] as String?,
      isFavorite: r['is_favorite'] as bool,
      processingState: r['processing_state'] as String,
      createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    );

class _Table<T> {
  final String name;
  final CloudRow Function(T) toRow;
  final T Function(CloudRow) fromRow;
  const _Table(this.name, this.toRow, this.fromRow);

  Box<T> get box => Hive.box<T>(name);
}

const _collections =
    _Table<CollectionModel>('collections', collectionToRow, collectionFromRow);
const _resources =
    _Table<ResourceModel>('resources', resourceToRow, resourceFromRow);

class SyncState {
  final bool running;
  final bool failed;
  final DateTime? lastSynced;
  const SyncState({this.running = false, this.failed = false, this.lastSynced});
}

final cloudStoreProvider = Provider<CloudStore>((_) => SupabaseStore());
final syncProvider = NotifierProvider<SyncService, SyncState>(SyncService.new);

/// Keeps the phone and the cloud the same.
///
/// The phone is always used first. Every local change is noted in the `app`
/// box and sent when possible, so changes made offline are not lost. When the
/// same item changed in two places, the one still waiting on this phone wins.
///
/// ponytail: every full sync downloads all rows. Fine for thousands of items;
/// add an updated_at cursor if vaults grow far beyond that.
class SyncService extends Notifier<SyncState> {
  static const _batch = 200;

  Box<dynamic> get _app => Hive.box<dynamic>('app');
  CloudStore get _cloud => ref.read(cloudStoreProvider);

  /// Writes that came from the cloud and must not be sent back.
  final _incoming = <String>{};
  Timer? _soon;
  Future<bool>? _current;
  int _version = 0;

  @override
  SyncState build() {
    final watchers = [_watch(_collections), _watch(_resources)];
    ref.onDispose(() {
      _soon?.cancel();
      for (final w in watchers) {
        w.cancel();
      }
    });
    return SyncState(lastSynced: _app.get('lastSynced') as DateTime?);
  }

  StreamSubscription<BoxEvent> _watch(_Table<dynamic> table) =>
      table.box.watch().listen((event) {
        final key = '${table.name}/${event.key}';
        if (_incoming.remove(key)) return;
        if (_app.get('owner') == null) return; // the first sync sends it all
        _note(key, deleted: event.deleted);
        _soon?.cancel();
        _soon = Timer(const Duration(seconds: 2), sync);
      });

  // The number lets a change made while sending survive the send.
  void _note(String key, {bool deleted = false}) =>
      _app.put('pending/$key', '${deleted ? 'delete' : 'put'}:${++_version}');

  Map<String, String> _pendingFor(String table) {
    final prefix = 'pending/$table/';
    return {
      for (final key in _app.keys.whereType<String>())
        if (key.startsWith(prefix))
          key.substring(prefix.length): _app.get(key) as String,
    };
  }

  int get pendingCount =>
      _pendingFor('collections').length + _pendingFor('resources').length;

  /// Brings both sides up to date. False when it could not.
  Future<bool> sync() async {
    // A sync already running may have missed the newest change.
    if (_current != null) await _current;
    return _current ??= _run().whenComplete(() => _current = null);
  }

  Future<bool> _run() async {
    final user = _cloud.userId;
    if (user == null) return false;
    state = SyncState(running: true, lastSynced: state.lastSynced);
    try {
      // Both downloads must succeed before anything local is touched.
      final (collections, resources) = await (
        _cloud.fetchAll('collections'),
        _cloud.fetchAll('resources'),
      ).wait.timeout(const Duration(seconds: 45));
      if (_cloud.userId != user) return false;

      final owner = _app.get('owner') as String?;
      if (owner != null && owner != user) await _clearLocal();
      final first = owner != user;
      if (first) await _dropUnusedDefaults(collections);

      var changed = await _merge(_collections, collections, first: first);
      changed = await _merge(_resources, resources, first: first) || changed;
      if (first) await _app.put('owner', user);

      await _send(_collections);
      await _send(_resources);
      if (changed || first) {
        ref
          ..invalidate(collectionsProvider)
          ..invalidate(resourcesProvider);
      }
      final now = DateTime.now();
      await _app.put('lastSynced', now);
      state = SyncState(lastSynced: now);
      return true;
    } catch (e) {
      debugPrint('[Sync] $e');
      state = SyncState(failed: true, lastSynced: state.lastSynced);
      return false;
    }
  }

  /// A returning user's cloud collections replace the starter ones this phone
  /// made, unless something was already saved in them.
  Future<void> _dropUnusedDefaults(List<CloudRow> cloud) async {
    if (cloud.isEmpty) return;
    final inCloud = {for (final row in cloud) row['id']};
    final used = {
      for (final r in _resources.box.values) ...r.collectionIds,
    };
    await _write(_collections, remove: [
      for (final c in defaultCollections)
        if (!inCloud.contains(c.id) &&
            !used.contains(c.id) &&
            _collections.box.containsKey(c.id))
          c.id,
    ]);
  }

  Future<bool> _merge<T>(_Table<T> table, List<CloudRow> cloud,
      {required bool first}) async {
    final box = table.box;
    final pending = _pendingFor(table.name);
    final cloudIds = {for (final row in cloud) row['id'] as String};
    final onlyHere = box.keys
        .cast<String>()
        .where((id) => !cloudIds.contains(id) && !pending.containsKey(id))
        .toList();

    // Items only on this phone are new on the first sync. Later it means they
    // were deleted on another device, unless the cloud came back completely
    // empty: then send everything again instead of wiping the phone.
    final upload = first || cloud.isEmpty;
    if (upload) {
      for (final id in onlyHere) {
        _note('${table.name}/$id');
      }
    }

    final put = <String, T>{};
    for (final row in cloud) {
      final id = row['id'] as String;
      if (pending.containsKey(id)) continue;
      final incoming = table.fromRow(row);
      final mine = box.get(id);
      if (mine == null ||
          jsonEncode(table.toRow(mine)) != jsonEncode(table.toRow(incoming))) {
        put[id] = incoming;
      }
    }
    final remove = upload ? const <String>[] : onlyHere;
    await _write(table, put: put, remove: remove);
    return put.isNotEmpty || remove.isNotEmpty;
  }

  Future<void> _write<T>(_Table<T> table,
      {Map<String, T> put = const {}, List<String> remove = const []}) async {
    _incoming.addAll([...put.keys, ...remove].map((id) => '${table.name}/$id'));
    await table.box.putAll(put);
    await table.box.deleteAll(remove);
  }

  Future<void> _send<T>(_Table<T> table) async {
    final pending = _pendingFor(table.name).entries.toList();
    for (var i = 0; i < pending.length; i += _batch) {
      final part = pending.skip(i).take(_batch).toList();
      final rows = [
        for (final e in part)
          if (table.box.get(e.key) case final T item) table.toRow(item),
      ];
      final gone = [
        for (final e in part)
          if (!table.box.containsKey(e.key)) e.key,
      ];
      if (rows.isNotEmpty) await _cloud.upsert(table.name, rows);
      if (gone.isNotEmpty) await _cloud.delete(table.name, gone);
      for (final e in part) {
        final key = 'pending/${table.name}/${e.key}';
        if (_app.get(key) == e.value) await _app.delete(key);
      }
    }
  }

  Future<void> _clearLocal() async {
    for (final table in <_Table<dynamic>>[_collections, _resources]) {
      final ids = table.box.keys.cast<String>().toList();
      _incoming.addAll(ids.map((id) => '${table.name}/$id'));
      await table.box.deleteAll(ids);
    }
    await _app.deleteAll(_app.keys
        .where((k) =>
            '$k'.startsWith('pending/') || k == 'owner' || k == 'lastSynced')
        .toList());
  }

  /// Sends what is waiting, then removes this account's data from the phone.
  /// Returns how many changes are not backed up; when that is not zero nothing
  /// is removed unless [force] is set.
  Future<int> leave({bool force = false}) async {
    _soon?.cancel();
    if (_app.get('owner') != null) {
      await sync();
      final waiting = pendingCount;
      if (waiting > 0 && !force) return waiting;
      await _clearLocal();
    }
    state = const SyncState();
    ref
      ..invalidate(collectionsProvider)
      ..invalidate(resourcesProvider);
    return 0;
  }
}
