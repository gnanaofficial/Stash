import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../models/place.dart';
import '../services/supabase_service.dart';

/// What the admins decided for everyone. Kept on the phone for offline use.
class AppConfig {
  final String announcement;
  final bool smartAnswers;
  final int aiDailyLimit;
  final List<PlaceModel> places;

  const AppConfig({
    this.announcement = '',
    this.smartAnswers = true,
    this.aiDailyLimit = 40,
    this.places = const [],
  });

  factory AppConfig.fromRows(List<dynamic> settings, List<dynamic> places) {
    final values = {for (final row in settings) row['key']: row['value']};
    T read<T>(String key, T fallback) =>
        values[key] is T ? values[key] as T : fallback;
    return AppConfig(
      announcement: read('announcement', '').trim(),
      smartAnswers: read('smart_answers', true),
      aiDailyLimit: read<num>('ai_daily_limit', 40).toInt(),
      places: [
        for (final p in places)
          PlaceModel(
            id: 'stash_${p['id']}',
            name: p['name'] as String,
            category: p['category'] as String,
            city: p['city'] as String,
            address: p['address'] as String,
            latitude: (p['latitude'] as num).toDouble(),
            longitude: (p['longitude'] as num).toDouble(),
            priceLevel: p['price'] as String,
            rating: 0,
          ),
      ],
    );
  }
}

class AdminChange {
  final String id;
  final String kind;
  final Map<String, dynamic> payload;
  final String createdBy;
  final DateTime createdAt;
  final Set<String> acceptedBy;

  const AdminChange({
    required this.id,
    required this.kind,
    required this.payload,
    required this.createdBy,
    required this.createdAt,
    required this.acceptedBy,
  });

  factory AdminChange.fromRow(Map<String, dynamic> row, List<dynamic> all) =>
      AdminChange(
        id: row['id'] as String,
        kind: row['kind'] as String,
        payload: (row['payload'] as Map).cast<String, dynamic>(),
        createdBy: row['created_by'] as String,
        createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
        acceptedBy: {
          for (final a in all)
            if (a['change_id'] == row['id']) a['user_id'] as String,
        },
      );

  /// The change in plain words, so an admin knows what they accept.
  String get summary {
    final value = payload['value'];
    return switch ((kind, payload['key'])) {
      ('setting', 'announcement') when '$value'.isEmpty =>
        'Remove the announcement',
      ('setting', 'announcement') => 'Announce to everyone: "$value"',
      ('setting', 'smart_answers') =>
        value == true ? 'Turn AI answers on' : 'Turn AI answers off',
      ('setting', 'ai_daily_limit') =>
        'Allow $value AI questions a day for each person',
      ('add_place', _) => [
          'Add ${payload['name']}',
          if ('${payload['address'] ?? ''}'.isNotEmpty) payload['address'],
          if ('${payload['price'] ?? ''}'.isNotEmpty) payload['price'],
        ].join(', '),
      ('remove_place', _) => 'Remove ${payload['name'] ?? 'a place'}',
      _ => 'Unknown change',
    };
  }
}

class AdminState {
  /// Null for everyone who is not an admin.
  final String? me;

  /// Every admin's account id and name.
  final Map<String, String> admins;
  final List<AdminChange> waiting;
  const AdminState({this.me, this.admins = const {}, this.waiting = const []});

  bool get isAdmin => me != null;
  int get needsMe => waiting.where((c) => !c.acceptedBy.contains(me)).length;
}

enum AdminResult { applied, waiting, wrongCode, locked, noCode, gone, failed }

/// Talks to the server, which decides everything. Tests replace it.
class AdminApi {
  Future<AppConfig> config() async {
    final db = SupabaseService.instance.client!;
    final (settings, places) = await (
      db.from('app_settings').select(),
      db.from('featured_places').select().order('created_at'),
    ).wait.timeout(const Duration(seconds: 15));
    await Hive.box<dynamic>('app')
        .put('appConfig', jsonEncode([settings, places]));
    return AppConfig.fromRows(settings, places);
  }

  Future<AdminState> admin() async {
    final service = SupabaseService.instance;
    final me = service.currentUser?.id;
    if (me == null) return const AdminState();
    final db = service.client!;
    final admins = await db.from('admins').select('user_id, name');
    if (!admins.any((a) => a['user_id'] == me)) return const AdminState();
    final (changes, approvals) = await (
      db
          .from('admin_changes')
          .select()
          .eq('status', 'waiting')
          .gt(
              'created_at',
              DateTime.now()
                  .toUtc()
                  .subtract(const Duration(days: 7))
                  .toIso8601String())
          .order('created_at'),
      db.from('admin_approvals').select('change_id, user_id'),
    ).wait;
    return AdminState(
      me: me,
      admins: {
        for (final a in admins) a['user_id'] as String: a['name'] as String,
      },
      waiting: [for (final c in changes) AdminChange.fromRow(c, approvals)],
    );
  }

  /// Returns the new change's id.
  Future<String> propose(String kind, Map<String, dynamic> payload) async =>
      await SupabaseService.instance.client!.rpc<String>('admin_propose',
          params: {'p_kind': kind, 'p_payload': payload});

  Future<String> accept(String id) async =>
      await SupabaseService.instance.client!
          .rpc<String>('admin_accept', params: {'p_id': id});

  Future<void> reject(String id) async => await SupabaseService.instance.client!
      .rpc<void>('admin_reject', params: {'p_id': id});

  Future<String> useCode(String id, String code) async =>
      await SupabaseService.instance.client!
          .rpc<String>('admin_use_code', params: {'p_id': id, 'p_code': code});
}

final adminApiProvider = Provider((_) => AdminApi());
final appConfigProvider =
    NotifierProvider<AppConfigNotifier, AppConfig>(AppConfigNotifier.new);
final adminProvider =
    NotifierProvider<AdminNotifier, AdminState>(AdminNotifier.new);

class AppConfigNotifier extends Notifier<AppConfig> {
  @override
  AppConfig build() {
    final saved = Hive.box<dynamic>('app').get('appConfig');
    if (saved is! String) return const AppConfig();
    try {
      final rows = jsonDecode(saved) as List;
      return AppConfig.fromRows(rows[0] as List, rows[1] as List);
    } catch (_) {
      return const AppConfig();
    }
  }

  Future<void> refresh() async {
    try {
      state = await ref.read(adminApiProvider).config();
    } catch (e) {
      debugPrint('[Config] $e'); // offline, or the tables are not there yet
    }
  }
}

class AdminNotifier extends Notifier<AdminState> {
  AdminApi get _api => ref.read(adminApiProvider);

  @override
  AdminState build() => const AdminState();

  Future<void> refresh() async {
    try {
      state = await _api.admin();
    } catch (e) {
      debugPrint('[Admin] $e');
      // Signed out: hide the admin parts at once, even without internet.
      if (!SupabaseService.instance.isAuthenticated) state = const AdminState();
    }
  }

  Future<AdminResult> _run(Future<String> Function() work) async {
    AdminResult result;
    try {
      result = switch (await work()) {
        'applied' => AdminResult.applied,
        'wrong' => AdminResult.wrongCode,
        'locked' => AdminResult.locked,
        'no_code' => AdminResult.noCode,
        _ => AdminResult.waiting,
      };
    } catch (e) {
      debugPrint('[Admin] $e');
      result =
          '$e'.contains('not_waiting') ? AdminResult.gone : AdminResult.failed;
    }
    await refresh();
    if (result == AdminResult.applied) {
      await ref.read(appConfigProvider.notifier).refresh();
    }
    return result;
  }

  /// Asks for a change. The id is null when the server refused it.
  Future<String?> propose(String kind, Map<String, dynamic> payload) async {
    String? id;
    await _run(() async {
      id = await _api.propose(kind, payload);
      return 'waiting';
    });
    return id;
  }

  Future<AdminResult> accept(String id) => _run(() => _api.accept(id));

  Future<AdminResult> reject(String id) => _run(() async {
        await _api.reject(id);
        return 'waiting';
      });

  Future<AdminResult> useCode(String id, String code) =>
      _run(() => _api.useCode(id, code));
}
