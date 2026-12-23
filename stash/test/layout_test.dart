import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/providers/admin_provider.dart';
import 'package:stash/core/providers/explore_provider.dart';
import 'package:stash/core/services/city_places.dart';
import 'package:stash/core/services/place_finder.dart';
import 'package:stash/core/services/prefs.dart';
import 'package:stash/core/theme/app_theme.dart';
import 'package:stash/core/theme/components.dart';
import 'package:stash/features/add/add_resource_sheet.dart';
import 'package:stash/features/add/item_actions.dart';
import 'package:stash/features/admin/admin_screen.dart';
import 'package:stash/features/admin/admin_sheets.dart';
import 'package:stash/features/assistant/ai_assistant_screen.dart';
import 'package:stash/features/auth/auth_screen.dart';
import 'package:stash/features/auth/splash.dart';
import 'package:stash/features/collection/collection_screen.dart';
import 'package:stash/features/explore/city_sheet.dart';
import 'package:stash/features/explore/place_detail_screen.dart';
import 'package:stash/features/home/home_screen.dart';
import 'package:stash/features/home/vault_tab.dart';
import 'package:stash/features/home/widgets/collection_sheet.dart';
import 'package:stash/features/inbox/smart_inbox_screen.dart';
import 'package:stash/features/profile/profile_screen.dart';
import 'package:stash/features/search/search_screen.dart';

/// Every screen must lay out without overflow on a small phone, a phone with
/// large text, and a tablet. Any overflow fails the test.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    // In memory: writes to disk never finish inside a widget test.
    Hive.registerAdapter(CollectionModelAdapter());
    Hive.registerAdapter(ResourceTypeAdapter());
    Hive.registerAdapter(ResourceModelAdapter());
    Hive.registerAdapter(PlaceModelAdapter());
    final collections =
        await Hive.openBox<CollectionModel>('collections', bytes: Uint8List(0));
    final resources =
        await Hive.openBox<ResourceModel>('resources', bytes: Uint8List(0));
    final places =
        await Hive.openBox<PlaceModel>('places', bytes: Uint8List(0));
    await Hive.openBox<dynamic>('app', bytes: Uint8List(0));
    for (final c in defaultCollections) {
      await collections.put(c.id, c);
    }
    for (final p in defaultCuratedPlaces) {
      await places.put(p.id, p..imageUrl = '');
    }
    for (final r in _samples) {
      await resources.put(r.id, r);
    }
  });

  tearDownAll(Hive.close);

  final screens = <String, Widget>{
    'auth': const AuthScreen(),
    'home': const HomeScreen(),
    'inbox': const SmartInboxScreen(),
    'collection': CollectionScreen(collection: defaultCollections[1]),
    'empty_collection': CollectionScreen(collection: defaultCollections[3]),
    'place': const PlaceDetailScreen(placeId: 'place_rameshwaram'),
    'assistant': const AiAssistantScreen(),
    'profile': const ProfileScreen(),
    'admin': const AdminScreen(),
    'add_place': const _SheetHost(AddPlaceSheet()),
    'code': const _SheetHost(CodeSheet(changeId: 'c1')),
    'search': const SearchScreen(),
    'add_sheet': const _SheetHost(AddResourceSheet()),
    'collection_sheet': const _SheetHost(CollectionSheet()),
    'city_sheet': const _SheetHost(CitySheet()),
  };
  testWidgets('a few words are enough to file a hidden Instagram reel',
      (tester) async {
    final reel = _r('hidden', 'col_unsorted',
        'https://www.instagram.com/reel/x', 'Instagram reel',
        state: 'needs_review');
    unawaited(Hive.box<ResourceModel>('resources').put(reel.id, reel));
    await _pump(tester, _SheetHost(AddResourceSheet(existing: reel)),
        const Size(412, 892), 1);
    await _settle(tester, '');
    await tester.enterText(
        find.byType(EditableText).at(1), 'Crispy dosa recipe');
    await tester.tap(find.text('Save'));
    await _settle(tester, '');
    final saved = Hive.box<ResourceModel>('resources').get('hidden')!;
    expect(saved.title, 'Crispy dosa recipe');
    expect(saved.collectionId, 'col_food');
    expect(saved.processingState, 'organized');
    unawaited(Hive.box<ResourceModel>('resources').delete('hidden'));
  });

  testWidgets('sign-up asks for the password twice and compares them',
      (tester) async {
    await _pump(tester, const AuthScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    expect(find.text('Re-enter password'), findsNothing);
    await tester.tap(find.text('Sign up'));
    await _settle(tester, '');
    expect(find.text('Re-enter password'), findsOneWidget);

    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(1), 'asha@example.com');
    await tester.enterText(fields.at(2), 'secret123');
    await tester.enterText(fields.at(3), 'secret124');
    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await _settle(tester, '');
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
  });

  test('home greets by time of day and says when things were saved', () {
    expect(greetingAt(9), 'Good morning');
    expect(greetingAt(12), 'Good afternoon');
    expect(greetingAt(2), 'Good evening');
    final now = DateTime(2026, 3, 1, 0, 30);
    expect(savedAgo(DateTime(2026, 2, 28, 23), now), 'Yesterday');
    expect(savedAgo(DateTime(2026, 3, 1), now), 'Today');
    expect(savedAgo(DateTime(2026, 2, 24), now), '5 days ago');
    expect(savedAgo(DateTime(2026, 1, 9), now), '9 Jan');
  });

  testWidgets('admins accept, reject, or apply a change with the code',
      (tester) async {
    final api = FakeAdminApi();
    await _pump(tester, const AdminScreen(), const Size(412, 892), 1, api: api);
    await _settle(tester, '');
    expect(find.text('Turn AI answers off'), findsOneWidget);
    expect(find.text('1 of 3 admins accepted'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await _settle(tester, '');
    expect(api.accepted, ['c1']);

    await tester.tap(find.text('Use code').first);
    await _settle(tester, '');
    await tester.enterText(find.byType(EditableText), 'guess');
    await tester.tap(find.text('Apply change'));
    await _settle(tester, '');
    expect(find.text('That code is wrong.'), findsOneWidget);
    expect(api.waiting, isNotEmpty);
    await tester.enterText(find.byType(EditableText), 'open-sesame');
    await tester.tap(find.text('Apply change'));
    await _settle(tester, '');
    expect(find.textContaining('Nothing is waiting'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('a switch only asks; it does not change the setting',
      (tester) async {
    final api = FakeAdminApi();
    await _pump(tester, const AdminScreen(), const Size(412, 892), 1, api: api);
    await _settle(tester, '');
    await tester.scrollUntilVisible(find.byType(CupertinoSwitch), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(CupertinoSwitch));
    await _settle(tester, '');
    expect(api.asked.single.$1, 'setting');
    expect(api.asked.single.$2, {'key': 'smart_answers', 'value': false});
    expect(tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch)).value,
        isTrue);
  });

  testWidgets('admin buttons show for admins and nobody else', (tester) async {
    for (final (api, seen) in [
      (FakeAdminApi(), findsOneWidget),
      (FakeAdminApi(admins: const {}), findsNothing),
    ]) {
      await _pump(tester, const HomeScreen(), const Size(412, 892), 1,
          api: api);
      final container =
          ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));
      await container.read(adminProvider.notifier).refresh();
      await container.read(appConfigProvider.notifier).refresh();
      await _settle(tester, '');
      expect(find.text('New: save reels faster'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Explore').last);
      await _settle(tester, '');
      expect(find.bySemanticsLabel('Add a place for everyone'), seen);
      await tester.tap(find.bySemanticsLabel('Home').last);
      await _settle(tester, '');
      await tester.tap(find.bySemanticsLabel('Profile').last);
      await _settle(tester, '');
      expect(find.text('Admin'), seen);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('adding a place sends it for approval', (tester) async {
    final api = FakeAdminApi();
    await _pump(
        tester, const _SheetHost(AddPlaceSheet()), const Size(412, 892), 1,
        api: api);
    await _settle(tester, '');
    await tester.tap(find.text('Send for approval'));
    await _settle(tester, '');
    expect(api.asked, isEmpty, reason: 'an empty form is not sent');
    await tester.enterText(find.byType(EditableText).at(0), 'Bhimas');
    await tester.enterText(
        find.byType(EditableText).at(1), 'Car Street, Tirupati');
    await tester.tap(find.text('Free'));
    await tester.tap(find.text('Send for approval'));
    await _settle(tester, '');
    final (kind, place) = api.asked.single;
    expect(kind, 'add_place');
    expect((place['name'], place['latitude'], place['price']),
        ('Bhimas', 13.63, 'Free'));
  });

  testWidgets('settings are remembered, and the splash clears by itself',
      (tester) async {
    await _pump(tester, const ProfileScreen(), const Size(412, 2000), 1);
    await _settle(tester, '');
    await tester.tap(find.byType(CupertinoSwitch).first);
    await _settle(tester, '');
    expect(Prefs.isOn(Prefs.askFirst), isTrue);
    await tester.tap(find.byType(CupertinoSwitch).first);
    await _settle(tester, '');
    expect(Prefs.isOn(Prefs.askFirst), isFalse);

    var done = 0;
    await _pump(tester, Splash(onDone: () => done++), const Size(412, 892), 1);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(done, 0);
    await tester.pump(const Duration(milliseconds: 700));
    expect(done, 1);
  });

  test('exports a table that cannot run formulas', () {
    final csv = exportCsv([
      _r('a', 'col_food', 'https://a.com', '=HYPERLINK("x")'),
      _r('b', 'col_food', 'https://b.com', 'Dosa, "crisp"'),
    ], defaultCollections)
        .split('\r\n');
    expect(csv.length, 3);
    expect(csv[1],
        startsWith('"\'=HYPERLINK(""x"")","https://a.com","Food & Spots"'));
    expect(csv[2], startsWith('"Dosa, ""crisp"""'));
  });

  test('describes changes in plain words', () {
    String say(String kind, Map<String, dynamic> payload) => AdminChange(
        id: '',
        kind: kind,
        payload: payload,
        createdBy: '',
        createdAt: DateTime(2026),
        acceptedBy: const {}).summary;
    expect(say('setting', {'key': 'announcement', 'value': ''}),
        'Remove the announcement');
    expect(say('setting', {'key': 'ai_daily_limit', 'value': 5}),
        'Allow 5 AI questions a day for each person');
    expect(say('add_place', {'name': 'Bhimas', 'address': 'Tirupati'}),
        'Add Bhimas, Tirupati');
  });

  testWidgets('back goes to Home first, and only a second press leaves',
      (tester) async {
    final left = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      left.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    int exits() => left.where((m) => m == 'SystemNavigator.pop').length;
    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await _settle(tester, '');
    }

    await _pump(tester, const HomeScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    for (final tab in ['Vault', 'Nearby', 'Explore', 'Assistant']) {
      await tester.tap(find.bySemanticsLabel(tab).last);
      await _settle(tester, '');
      await back();
      expect(find.textContaining('Good '), findsOneWidget, reason: tab);
    }
    expect(exits(), 0);

    // A page opened from Home, then the guest sign-in page, step back too.
    await tester.tap(find.bySemanticsLabel('Profile').last);
    await _settle(tester, '');
    await tester.tap(find.text('Sign in or create an account'));
    await _settle(tester, '');
    expect(find.text('Forgot password?'), findsOneWidget);
    await back();
    expect(find.text('Sign in or create an account'), findsOneWidget);
    await back();
    expect(exits(), 0);

    await back();
    expect(exits(), 0, reason: 'the first press only asks');
    await tester.binding.handlePopRoute();
    expect(exits(), 1);
  });

  testWidgets('the Vault header drops in and has no bell or profile',
      (tester) async {
    await _pump(tester, const HomeScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    await tester.tap(find.bySemanticsLabel('Vault').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final title = find.text('New collection');
    final above = tester.getTopLeft(title).dy;
    await _settle(tester, '');
    expect(tester.getTopLeft(title).dy, greaterThan(above + 40));
    expect(find.byIcon(CupertinoIcons.bell), findsNothing);
    expect(find.byIcon(CupertinoIcons.person), findsNothing);
  });

  testWidgets('titles and search fields line up on every tab', (tester) async {
    await _pump(tester, const HomeScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    final boxes = <Rect>{};
    for (final (tab, hint) in const [
      ('Home', 'Search your vault'),
      ('Vault', 'Search your vault'),
      ('Nearby', 'City, area or name'),
      ('Explore', 'Places or areas'),
    ]) {
      await tester.tap(find.bySemanticsLabel(tab).last);
      await _settle(tester, '');
      final text = find.text(hint);
      final field = find.ancestor(
          of: text,
          matching: find
              .byWidgetPredicate((w) => w is VaultSearchBar || w is AppField));
      final r = tester.getRect(field.first);
      boxes.add(Rect.fromLTRB(
          r.left, r.top.roundToDouble(), r.right, r.bottom.roundToDouble()));
    }
    expect(boxes, hasLength(1), reason: '$boxes');
  });

  testWidgets('cards fall into the box on sign-up and in the chat',
      (tester) async {
    double cardTop() => tester.getTopLeft(find.byIcon(CupertinoIcons.link)).dy;
    for (final screen in const [AuthScreen(), AiAssistantScreen()]) {
      await _pump(tester, screen, const Size(412, 892), 1);
      await tester.pump(const Duration(milliseconds: 300));
      final falling = cardTop();
      await tester.pump(const Duration(milliseconds: 1700));
      expect(cardTop(), greaterThan(falling + 60));
      await tester.pumpWidget(const SizedBox());
    }
  });

  const sizes = {
    'small': (Size(360, 640), 1.0),
    'large_text': (Size(412, 892), 1.6),
    'phone': (Size(412, 892), 1.0),
    'tablet': (Size(1024, 768), 1.0),
  };

  for (final MapEntry(key: sizeName, value: (size, scale)) in sizes.entries) {
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      testWidgets('$name fits $sizeName', (tester) async {
        await _pump(tester, screen, size, scale);
        await _settle(tester, '${name}_$sizeName');
        if (name == 'home') {
          for (final tab in ['Assistant', 'Vault', 'Nearby', 'Explore']) {
            await tester.tap(find.bySemanticsLabel(tab).last);
            await _settle(tester, '${tab.toLowerCase()}_$sizeName');
          }
        }
        if (name == 'assistant') {
          await tester.tap(find.text('Latest saves'));
          await tester.pump(const Duration(milliseconds: 450));
          await _settle(tester, 'chat_$sizeName');
        }
      });
    }
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, Size size, double scale,
    {AdminApi? api}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      locateProvider.overrideWithValue(() async => (13.63, 79.42)),
      cityPlacesProvider.overrideWithValue(_FakePlaces()),
      adminApiProvider.overrideWithValue(api ?? FakeAdminApi()),
      geocoderProvider.overrideWithValue((_) async => (13.63, 79.42)),
    ],
    child: MaterialApp(
      scaffoldMessengerKey: messengerKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: screen,
    ),
  ));
}

Future<void> _settle(WidgetTester tester, String name) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await shoot(tester, name);
}

Future<void> shoot(WidgetTester tester, String name) async {}

/// Behaves like the server with three admins, of whom 'me' is one.
class FakeAdminApi extends AdminApi {
  FakeAdminApi(
      {this.admins = const {
        'me': 'asha@x.com',
        'b': 'ravi@x.com',
        'c': 'very.long.name.for.an.admin@example.com'
      }});

  final Map<String, String> admins;
  final asked = <(String, Map<String, dynamic>)>[];
  final accepted = <String>[];
  final rejected = <String>[];
  AppConfig current = const AppConfig(announcement: 'New: save reels faster');
  late List<AdminChange> waiting = [
    AdminChange(
        id: 'c1',
        kind: 'setting',
        payload: const {'key': 'smart_answers', 'value': false},
        createdBy: 'b',
        createdAt: DateTime(2026),
        acceptedBy: const {'b'}),
  ];

  @override
  Future<AppConfig> config() async => current;
  @override
  Future<AdminState> admin() async => admins.containsKey('me')
      ? AdminState(me: 'me', admins: admins, waiting: waiting)
      : const AdminState();
  @override
  Future<String> propose(String kind, Map<String, dynamic> payload) async {
    asked.add((kind, payload));
    return 'c2';
  }

  @override
  Future<String> accept(String id) async {
    accepted.add(id);
    return 'waiting';
  }

  @override
  Future<void> reject(String id) async {
    rejected.add(id);
    waiting = [];
  }

  @override
  Future<String> useCode(String id, String code) async {
    if (code != 'open-sesame') return 'wrong';
    waiting = [];
    current = const AppConfig(smartAnswers: false);
    return 'applied';
  }
}

class _FakePlaces extends CityPlaces {
  @override
  Future<City?> cityAt(double latitude, double longitude) async =>
      City('Thiruvananthapuram', 'Kerala', latitude, longitude, auto: true);

  @override
  Future<List<PlaceModel>> load(City city) async => defaultCuratedPlaces;
}

class _SheetHost extends StatefulWidget {
  final Widget sheet;
  const _SheetHost(this.sheet);

  @override
  State<_SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<_SheetHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => showAppSheet(context, (_) => widget.sheet));
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

ResourceModel _r(String id, String col, String url, String title,
        {String notes = '',
        List<String>? tags,
        String? place,
        String? state}) =>
    ResourceModel(
      id: id,
      collectionId: col,
      url: url,
      title: title,
      notes: notes,
      tags: tags,
      locationName: place,
      latitude: place == null ? null : 12.97 + id.length / 100,
      longitude: place == null ? null : 77.59,
      type: ResourceModel.detectType(url),
      source: ResourceModel.detectSource(url),
      createdAt: DateTime(2026, 1, id.length),
      processingState: state ?? 'organized',
    );

final _samples = [
  _r('a', 'col_food', 'https://instagram.com/reel/podi',
      'Ghee podi idli at Rameshwaram Cafe',
      notes: 'Go before 8am',
      tags: ['food', 'breakfast'],
      place: 'Bengaluru, India'),
  _r('ab', 'col_github', 'https://github.com/flutter/flutter',
      'flutter/flutter',
      state: 'needs_review'),
  _r('abc', 'col_design', 'https://youtube.com/watch?v=1',
      'Designing calm interfaces: a very long talk title that has to wrap and truncate',
      tags: ['design', 'talk']),
  _r('abcd', 'col_food', 'https://instagram.com/reel/dosa', 'Benne dosa crawl',
      place: 'Bengaluru, India', state: 'needs_review'),
  _r('abcde', 'col_github', 'https://example.com/spec.pdf',
      'System design notes',
      notes: 'Chapter 4 on queues', tags: ['pdf']),
];
