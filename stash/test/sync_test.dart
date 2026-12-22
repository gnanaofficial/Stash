import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/providers/app_providers.dart';
import 'package:stash/core/services/supabase_service.dart';
import 'package:stash/core/services/sync_service.dart';

class FakeCloud implements CloudStore {
  @override
  String? userId = 'ann';
  bool down = false;

  /// user -> table -> id -> row
  final data = <String, Map<String, Map<String, CloudRow>>>{};
  Map<String, CloudRow> table(String name) =>
      data.putIfAbsent(userId!, () => {}).putIfAbsent(name, () => {});

  void _check() {
    if (down) throw const SocketException('down');
  }

  @override
  Future<List<CloudRow>> fetchAll(String name) async {
    _check();
    // Through JSON, like the real thing.
    return (jsonDecode(jsonEncode(table(name).values.toList())) as List)
        .cast<CloudRow>();
  }

  @override
  Future<void> upsert(String name, List<CloudRow> rows) async {
    _check();
    for (final row in rows) {
      table(name)[row['id'] as String] = row;
    }
  }

  @override
  Future<void> delete(String name, List<String> ids) async {
    _check();
    ids.forEach(table(name).remove);
  }
}

ResourceModel item(String id, {String title = 'T', String col = 'col_food'}) =>
    ResourceModel(
      id: id,
      collectionId: col,
      url: 'https://a.com/$id',
      title: title,
      tags: ['x'],
      createdAt: DateTime(2026, 1, 1, 10, 30, 5, 123, 456),
    );

void main() {
  late Directory dir;
  late ProviderContainer phone;
  final cloud = FakeCloud();

  setUpAll(() {
    Hive.registerAdapter(CollectionModelAdapter());
    Hive.registerAdapter(ResourceTypeAdapter());
    Hive.registerAdapter(ResourceModelAdapter());
  });

  setUp(() async {
    cloud
      ..data.clear()
      ..down = false
      ..userId = 'ann';
    dir = Directory.systemTemp.createTempSync('stash_sync');
    Hive.init(dir.path);
    await Hive.openBox<CollectionModel>('collections');
    await Hive.openBox<ResourceModel>('resources');
    await Hive.openBox<dynamic>('app');
    phone = ProviderContainer(
        overrides: [cloudStoreProvider.overrideWithValue(cloud)]);
    phone.read(collectionsProvider); // creates the starter collections
    phone.read(syncProvider);
  });

  tearDown(() async {
    phone.dispose();
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  Future<bool> sync() async {
    await pumpEventQueue();
    return phone.read(syncProvider.notifier).sync();
  }

  ResourcesNotifier items() => phone.read(resourcesProvider.notifier);
  List<String> here() =>
      phone.read(resourcesProvider).map((r) => r.id).toList()..sort();
  Iterable<String> there() => cloud.table('resources').keys;
  int pending() => phone.read(syncProvider.notifier).pendingCount;

  test('first sign-in uploads what was saved offline', () async {
    await items().addResource(item('a'));
    expect(await sync(), isTrue);
    expect(there(), ['a']);
    expect(cloud.table('collections').length, defaultCollections.length);
    expect(pending(), 0);
  });

  test('a new phone gets everything, unchanged', () async {
    cloud.table('resources')['c'] = resourceToRow(item('c', title: 'Cloud'));
    cloud.table('collections')['mine'] = collectionToRow(CollectionModel(
        id: 'mine',
        name: 'Mine',
        emoji: 'icon_1',
        colorIndex: 2,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026)));
    await sync();
    expect(here(), ['c']);
    expect(resourceToRow(phone.read(resourcesProvider).single),
        cloud.table('resources')['c']);
    // Unused starter collections do not pile up next to the user's own.
    expect(phone.read(collectionsProvider).map((c) => c.id), ['mine']);
  });

  test('edits and deletes travel both ways', () async {
    await items().addResource(item('a'));
    await items().addResource(item('b'));
    await sync();

    await items().addResource(item('a', title: 'Edited'));
    await items().deleteResource('b');
    await sync();
    expect(there(), ['a']);
    expect(cloud.table('resources')['a']!['title'], 'Edited');

    cloud.table('resources')['z'] = resourceToRow(item('z'));
    cloud.table('resources').remove('a');
    await sync();
    expect(here(), ['z']);
    expect(pending(), 0);
  });

  test('offline changes wait and are not overwritten', () async {
    await items().addResource(item('a'));
    await sync();
    cloud.down = true;
    await items().addResource(item('a', title: 'Mine'));
    await items().addResource(item('b'));
    expect(await sync(), isFalse);
    expect(pending(), 2);
    expect(here(), ['a', 'b']);

    cloud.down = false;
    cloud.table('resources')['a']!['title'] = 'Other phone';
    await sync();
    expect(cloud.table('resources')['a']!['title'], 'Mine');
    expect(there(), containsAll(['a', 'b']));
    expect(pending(), 0);
  });

  test('an unexpectedly empty cloud never wipes the phone', () async {
    await items().addResource(item('a'));
    await sync();
    cloud.data.clear();
    await sync();
    expect(here(), ['a']);
    expect(there(), ['a']);
  });

  test('signing out clears the phone only when everything is backed up',
      () async {
    await items().addResource(item('a'));
    await sync();
    cloud.down = true;
    await items().addResource(item('b'));
    await pumpEventQueue();
    final notifier = phone.read(syncProvider.notifier);
    expect(await notifier.leave(), 1);
    expect(here(), ['a', 'b']);

    cloud.down = false;
    expect(await notifier.leave(), 0);
    expect(here(), isEmpty);
    expect(there(), containsAll(['a', 'b']));
  });

  test('one account never sees or receives another account\'s items', () async {
    await items().addResource(item('a'));
    await sync();
    cloud.userId = 'bob';
    await sync();
    expect(here(), isEmpty);
    expect(there(), isEmpty);
    cloud.userId = 'ann';
    expect(there(), ['a']);
  });

  test('deleting a collection reaches the cloud with its moved items',
      () async {
    await items().addResource(item('a'));
    await sync();
    await phone.read(collectionsProvider.notifier).deleteCollection('col_food');
    await sync();
    expect(cloud.table('collections').keys, isNot(contains('col_food')));
    expect(cloud.table('resources')['a']!['collection_id'], 'col_unsorted');
  });

  test('refuses database keys that must not be in an app', () {
    String jwt(String role) =>
        'h.${base64Url.encode(utf8.encode('{"role":"$role"}'))}.s';
    expect(isSecretKey('sb_secret_abc'), isTrue);
    expect(isSecretKey(jwt('service_role')), isTrue);
    expect(isSecretKey(jwt('anon')), isFalse);
    expect(isSecretKey('sb_publishable_abc'), isFalse);
  });
}
