import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import '../models/place.dart';
import '../models/resource.dart';
import '../services/link_parser.dart';
import '../services/supabase_service.dart';

/// A place or link in a shared collection, with who voted for it.
class SharedItem {
  final String id;
  final String? addedBy;
  final String key;
  final String title;
  final String category;
  final String city;
  final String address;
  final double? latitude;
  final double? longitude;
  final String url;
  final String imageUrl;
  final String fromTitle;
  final DateTime createdAt;
  final Set<String> votes;

  SharedItem.fromRow(Map<dynamic, dynamic> r)
      : id = r['id'] as String,
        addedBy = r['added_by'] as String?,
        key = r['key'] as String,
        title = r['title'] as String,
        category = r['category'] as String,
        city = r['city'] as String,
        address = r['address'] as String,
        latitude = (r['latitude'] as num?)?.toDouble(),
        longitude = (r['longitude'] as num?)?.toDouble(),
        url = r['url'] as String,
        imageUrl = r['image_url'] as String,
        fromTitle = r['from_title'] as String,
        createdAt = DateTime.parse(r['created_at'] as String),
        votes = {
          for (final v in r['shared_votes'] as List) v['user_id'] as String,
        };

  bool get isPlace => latitude != null && longitude != null;
  LatLng get at => LatLng(latitude!, longitude!);

  /// The same place as it would be saved in this person's own vault.
  PlaceModel toPlace() => PlaceModel(
        id: key,
        name: title,
        category: category.isEmpty ? 'experience' : category,
        city: city,
        address: address,
        latitude: latitude!,
        longitude: longitude!,
        priceLevel: '',
        rating: 0,
        imageUrl: imageUrl,
      );
}

String _clip(String text, int max) => text.runes.length <= max
    ? text
    : String.fromCharCodes(text.runes.take(max));
String _webOnly(String url) =>
    RegExp(r'^https?://').hasMatch(url) && url.length <= 2000 ? url : '';

Map<String, Object?> rowOfPlace(PlaceModel p, {String from = ''}) => {
      'key': p.id,
      'title': _clip(p.name, 300),
      'category': p.category,
      'city': _clip(p.city, 80),
      'address': _clip(p.address, 300),
      'latitude': p.latitude,
      'longitude': p.longitude,
      'url': '',
      'image_url': _webOnly(p.imageUrl),
      'from_title': _clip(from, 300),
    };

Map<String, Object?> rowOfLink(ResourceModel r) => {
      'key': _clip(linkKey(r.url), 2000),
      'title': _clip(r.title.trim().isEmpty ? r.url : r.title, 300),
      'category': '',
      'city': '',
      'address': '',
      'latitude': null,
      'longitude': null,
      'url': _webOnly(r.url),
      'image_url': _webOnly(r.thumbnailUrl),
      'from_title': '',
    };

class SharedCollection {
  final String id;
  final String name;
  final String ownerId;
  final String code;

  /// Account id and name, whoever joined first in front.
  final Map<String, String> members;

  /// Most votes first; the older one wins a tie.
  final List<SharedItem> items;

  SharedCollection.fromRow(Map<dynamic, dynamic> r)
      : id = r['id'] as String,
        name = r['name'] as String,
        ownerId = r['owner_id'] as String,
        code = r['code'] as String,
        members = {
          for (final m in [
            ...r['shared_members'] as List
          ]..sort((a, b) => '${a['joined_at']}'.compareTo('${b['joined_at']}')))
            m['user_id'] as String: m['name'] as String,
        },
        items = [
          for (final i in r['shared_items'] as List)
            SharedItem.fromRow(i as Map)
        ]..sort(_byVotes);

  static int _byVotes(SharedItem a, SharedItem b) =>
      a.votes.length != b.votes.length
          ? b.votes.length.compareTo(a.votes.length)
          : a.createdAt.compareTo(b.createdAt);

  /// "ABCD-EFGH", easier to read out loud.
  String get niceCode => '${code.substring(0, 4)}-${code.substring(4)}';

  String get invite => 'Join "$name" on Stash to add places and vote.\n\n'
      'In Stash open Vault, tap Share with friends, then Join, '
      'and enter this code: $niceCode';
}

/// Finds the code in whatever was pasted, the whole invitation included.
String? codeIn(String text) {
  final whole = text.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(whole)) return whole;
  return RegExp(r'\b([A-HJ-NP-Z2-9]{4})-([A-HJ-NP-Z2-9]{4})\b')
      .allMatches(text)
      .map((m) => '${m.group(1)}${m.group(2)}')
      .lastOrNull;
}

enum SharedAnswer { ok, wrongCode, locked, full, notReady, failed }

class SharedState {
  /// Null for guests.
  final String? me;
  final List<SharedCollection> all;

  /// The database does not have the tables yet.
  final bool notReady;
  const SharedState({this.me, this.all = const [], this.notReady = false});
}

/// Talks to the server, which decides who may do what. Tests replace it.
class SharedApi {
  static const _tree = 'id,name,owner_id,code,'
      'shared_members(user_id,name,joined_at),'
      'shared_items(id,added_by,key,title,category,city,address,latitude,'
      'longitude,url,image_url,from_title,created_at,shared_votes(user_id))';

  String? get me => SupabaseService.instance.currentUser?.id;
  String get myName => SupabaseService.instance.displayName ?? '';
  static const _wait = Duration(seconds: 15);

  Future<List<dynamic>> load() => SupabaseService.instance.client!
      .from('shared_collections')
      .select(_tree)
      .order('created_at')
      .timeout(_wait);

  Future<String> create(String name) =>
      SupabaseService.instance.client!.rpc<String>('create_shared',
          params: {'p_name': name, 'p_me': myName}).timeout(_wait);

  /// The collection's id, or `wrong`, `locked` or `full`.
  Future<String> join(String code) =>
      SupabaseService.instance.client!.rpc<String>('join_shared',
          params: {'p_code': code, 'p_me': myName}).timeout(_wait);

  Future<void> add(String collection, List<Map<String, Object?>> rows) =>
      SupabaseService.instance.client!.from('shared_items').upsert([
        for (final r in rows) {...r, 'collection_id': collection},
      ],
          onConflict: 'collection_id,key',
          ignoreDuplicates: true).timeout(_wait);

  Future<void> removeItem(String id) => SupabaseService.instance.client!
      .from('shared_items')
      .delete()
      .eq('id', id)
      .timeout(_wait);

  Future<void> vote(String item, bool on) {
    final votes = SupabaseService.instance.client!.from('shared_votes');
    return (on
            ? votes.upsert({'item_id': item},
                onConflict: 'item_id,user_id', ignoreDuplicates: true)
            : votes.delete().eq('item_id', item).eq('user_id', me!))
        .timeout(_wait);
  }

  Future<void> rename(String id, String name) =>
      SupabaseService.instance.client!
          .from('shared_collections')
          .update({'name': name})
          .eq('id', id)
          .timeout(_wait);

  Future<void> delete(String id) => SupabaseService.instance.client!
      .from('shared_collections')
      .delete()
      .eq('id', id)
      .timeout(_wait);

  Future<void> removeMember(String id, String user) =>
      SupabaseService.instance.client!.rpc<void>('remove_shared_member',
          params: {'p_id': id, 'p_user': user}).timeout(_wait);
}

final sharedApiProvider = Provider((_) => SharedApi());
final sharedProvider =
    NotifierProvider<SharedNotifier, SharedState>(SharedNotifier.new);

class SharedNotifier extends Notifier<SharedState> {
  SharedApi get _api => ref.read(sharedApiProvider);
  Box<dynamic> get _app => Hive.box<dynamic>('app');

  /// Goes up with every change made here, so a slower answer from before the
  /// change does not undo it on screen.
  int _changes = 0;

  @override
  SharedState build() {
    final me = _api.me;
    final kept = _app.get('shared');
    // Kept for offline, and only for the account it belongs to.
    if (me == null || kept is! Map || kept['me'] != me) {
      return SharedState(me: me);
    }
    try {
      return SharedState(
          me: me, all: _read(jsonDecode(kept['rows'] as String) as List));
    } catch (_) {
      return SharedState(me: me);
    }
  }

  List<SharedCollection> _read(List<dynamic> rows) =>
      [for (final r in rows) SharedCollection.fromRow(r as Map)];

  Future<bool> refresh() async {
    final me = _api.me;
    if (me == null) {
      state = const SharedState();
      return false;
    }
    final before = _changes;
    try {
      final rows = await _api.load();
      if (before != _changes || _api.me != me) return true;
      state = SharedState(me: me, all: _read(rows));
      await _app.put('shared', {'me': me, 'rows': jsonEncode(rows)});
      return true;
    } catch (e) {
      debugPrint('[Shared] $e');
      final missing = _missing(e);
      if (missing || state.me != me) {
        state = SharedState(
          me: me,
          all: state.me == me ? state.all : const [],
          notReady: missing,
        );
      }
      return false;
    }
  }

  static bool _missing(Object e) =>
      e is PostgrestException &&
      const {'PGRST205', 'PGRST202', '42P01'}.contains(e.code);

  Future<SharedAnswer> _run(Future<void> Function() work) async {
    _changes++;
    var answer = SharedAnswer.ok;
    try {
      await work();
    } catch (e) {
      debugPrint('[Shared] $e');
      answer = _missing(e)
          ? SharedAnswer.notReady
          : '$e'.contains('too_many')
              ? SharedAnswer.full
              : SharedAnswer.failed;
    }
    _changes++;
    await refresh();
    return answer;
  }

  /// The new collection's id comes with it when that worked.
  Future<(SharedAnswer, String?)> create(String name) async {
    String? id;
    final answer = await _run(() async => id = await _api.create(name));
    return (answer, id);
  }

  Future<(SharedAnswer, String?)> join(String code) async {
    var said = '';
    final answer = await _run(() async => said = await _api.join(code));
    if (answer != SharedAnswer.ok) return (answer, null);
    return switch (said) {
      'wrong' => (SharedAnswer.wrongCode, null),
      'locked' => (SharedAnswer.locked, null),
      'full' => (SharedAnswer.full, null),
      _ => (SharedAnswer.ok, said),
    };
  }

  Future<SharedAnswer> add(String id, List<Map<String, Object?>> rows) =>
      _run(() => _api.add(id, rows));
  Future<SharedAnswer> removeItem(String id) => _run(() => _api.removeItem(id));
  Future<SharedAnswer> rename(String id, String name) =>
      _run(() => _api.rename(id, name));
  Future<SharedAnswer> delete(String id) => _run(() => _api.delete(id));
  Future<SharedAnswer> removeMember(String id, String user) =>
      _run(() => _api.removeMember(id, user));

  /// Shown at once; the server's answer follows.
  Future<SharedAnswer> vote(SharedItem item) {
    final me = state.me!;
    final on = !item.votes.contains(me);
    on ? item.votes.add(me) : item.votes.remove(me);
    for (final c in state.all) {
      c.items.sort(SharedCollection._byVotes);
    }
    state = SharedState(me: me, all: [...state.all], notReady: state.notReady);
    return _run(() => _api.vote(item.id, on));
  }
}

/// What to say when something did not work.
String sharedProblem(SharedAnswer answer) => switch (answer) {
      SharedAnswer.wrongCode =>
        'No collection has that code. Check it with your friend.',
      SharedAnswer.locked => 'Too many wrong codes. Try again in an hour.',
      SharedAnswer.full => 'That collection is full.',
      SharedAnswer.notReady =>
        'Sharing is not switched on for Stash yet. Please try again later.',
      _ => 'That did not work. Check your internet and try again.',
    };
