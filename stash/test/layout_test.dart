import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:latlong2/latlong.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/providers/admin_provider.dart';
import 'package:stash/core/providers/explore_provider.dart';
import 'package:stash/core/providers/shared_provider.dart';
import 'package:stash/core/services/city_places.dart';
import 'package:stash/core/services/place_finder.dart';
import 'package:stash/core/services/phone.dart';
import 'package:stash/core/services/prefs.dart';
import 'package:stash/core/services/recipe.dart';
import 'package:stash/core/services/reel_places.dart';
import 'package:stash/core/theme/app_theme.dart';
import 'package:stash/core/theme/components.dart';
import 'package:stash/core/theme/resource_components.dart';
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
import 'package:stash/features/cook/cook_screen.dart';
import 'package:stash/features/explore/post_places_sheet.dart';
import 'package:stash/features/explore/screenshot_sheet.dart';
import 'package:stash/features/explore/surprise_sheet.dart';
import 'package:stash/features/home/home_screen.dart';
import 'package:stash/features/home/vault_tab.dart';
import 'package:stash/features/home/widgets/collection_sheet.dart';
import 'package:stash/features/inbox/smart_inbox_screen.dart';
import 'package:stash/features/location/location_feed_screen.dart';
import 'package:stash/features/location/nearby_alerts_sheet.dart';
import 'package:stash/features/profile/profile_screen.dart';
import 'package:stash/features/search/search_screen.dart';
import 'package:stash/features/shared/shared_screen.dart';
import 'package:stash/features/shared/shared_sheets.dart';
import 'package:stash/features/shared/swipe_screen.dart';
import 'package:stash/features/story/story_painter.dart';
import 'package:stash/features/story/story_screen.dart';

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
    'post_places':
        _SheetHost(PostPlacesSheet(_listPost, placesInPost(_listPost)!)),
    'alerts_sheet': const _SheetHost(NearbyAlertsSheet()),
    'shared': const SharedScreen(id: 'goa'),
    'shared_empty': const SharedScreen(id: 'new'),
    'shared_gone': const SharedScreen(id: 'nothing'),
    'start_shared': const _SheetHost(StartSharedSheet()),
    'add_shared': const _SheetHost(AddToSharedSheet('goa')),
    'share_item': _SheetHost(ShareItemSheet(_listPost)),
    'people': const _SheetHost(PeopleSheet('goa')),
    'swipe': const SwipeScreen(id: 'goa'),
    'swipe_done': const SwipeScreen(id: 'new'),
    'cook': CookScreen(title: 'Chicken biryani for a crowd', recipe: _recipe),
    'story': const StoryScreen(_story),
    'surprise': const _SheetHost(SurpriseSheet()),
    'screenshot': _SheetHost(ScreenshotSheet(File('missing.png'))),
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
    await tester.tap(find.byType(CupertinoSwitch).at(1));
    await _settle(tester, '');
    expect(Prefs.isOn(Prefs.askFirst), isTrue);
    await tester.tap(find.byType(CupertinoSwitch).at(1));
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

  group('a place grows out of its card', () {
    Finder page() => find.byType(PlaceDetailScreen);
    Future<Rect> openExplore(WidgetTester tester) async {
      await _pump(tester, const HomeScreen(), const Size(412, 892), 1);
      await _settle(tester, '');
      await tester.tap(find.bySemanticsLabel('Explore').last);
      await _settle(tester, '');
      // Second row: partly behind the menu, like in real use.
      return tester.getRect(find.descendant(
          of: find
              .ancestor(
                  of: find.text('Commercial Street Bazaar'),
                  matching: find.byType(Pressable))
              .first,
          matching: find.byType(NetImage)));
    }

    /// What is seen of the page: its photo, wherever it is right now.
    Rect photo(WidgetTester tester) => tester.getRect(
        find.descendant(of: page(), matching: find.byType(NetImage)).first);

    testWidgets('in one movement, and back again', (tester) async {
      final card = await openExplore(tester);
      final stored = Hive.box<PlaceModel>('places').length;
      await tester.tapAt(card.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect((photo(tester).topLeft - card.topLeft).distance, lessThan(3));
      expect(photo(tester).width, closeTo(card.width, 3));
      var last = photo(tester).width;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        expect(photo(tester).width, greaterThan(last), reason: 'only grows');
        last = photo(tester).width;
      }
      await _settle(tester, '');
      expect(photo(tester), const Rect.fromLTWH(0, 0, 412, 440));
      expect(Hive.box<PlaceModel>('places').length, stored,
          reason: 'looking at a place does not store it');

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect((photo(tester).topLeft - card.topLeft).distance, lessThan(12));
      // Nearly gone by then, so the menu in front of the card shows through.
      final seen = tester.widget<Opacity>(
          find.ancestor(of: page(), matching: find.byType(Opacity)).first);
      expect(seen.opacity, lessThan(0.15));
      await _settle(tester, '');
      expect(page(), findsNothing);
    });

    testWidgets('dragging it down closes it', (tester) async {
      final card = await openExplore(tester);
      Future<void> open() async {
        await tester.tapAt(card.center);
        await _settle(tester, '');
      }

      Future<void> drag(double by, {double start = 200}) async {
        final finger = await tester.startGesture(Offset(200, start));
        for (var i = 0; i < 10; i++) {
          await finger.moveBy(Offset(0, by / 10));
          await tester.pump(const Duration(milliseconds: 30));
        }
        // Rests before letting go, so it is a drag and not a flick.
        for (var i = 0; i < 4; i++) {
          await finger.moveBy(const Offset(0, 0.1));
          await tester.pump(const Duration(milliseconds: 60));
        }
        if (by > 60) {
          expect(photo(tester).top, greaterThan(20), reason: 'follows');
          expect(photo(tester).width, lessThan(412), reason: 'shrinks');
        }
        await finger.up();
        await _settle(tester, '');
      }

      await open();
      await drag(80);
      expect(page(), findsOneWidget, reason: 'a short pull springs back');
      expect(photo(tester), const Rect.fromLTWH(0, 0, 412, 440));
      await drag(300);
      expect(page(), findsNothing);
      expect(find.bySemanticsLabel('Explore').last, findsOneWidget);

      await open();
      await tester.flingFrom(const Offset(200, 200), const Offset(0, 90), 1500);
      await _settle(tester, '');
      expect(page(), findsNothing, reason: 'a quick flick closes it too');
    });

    testWidgets('scrolling the page does not close it', (tester) async {
      tester.view.viewPadding = FakeViewPadding.zero;
      final card = await openExplore(tester);
      await tester.tapAt(card.center);
      await _settle(tester, '');
      final list =
          find.descendant(of: page(), matching: find.byType(CustomScrollView));
      tester.view.physicalSize = const Size(412, 500); // now it can scroll
      await _settle(tester, '');
      await tester.drag(list, const Offset(0, -200));
      await _settle(tester, '');
      expect(photo(tester).top, lessThan(-100));
      await tester.drag(list, const Offset(0, 60));
      await _settle(tester, '');
      expect(page(), findsOneWidget);
    });
  });

  testWidgets('saves the places a post lists, and plans a day with them',
      (tester) async {
    final places = Hive.box<PlaceModel>('places');
    final before = places.keys.toSet();
    addTearDown(() => places
        .deleteAll(places.keys.where((k) => !before.contains(k)).toList()));
    await _pump(
        tester,
        _SheetHost(PostPlacesSheet(_listPost, placesInPost(_listPost)!)),
        const Size(412, 892),
        1);
    await _settle(tester, '');
    expect(find.text('5 places in this post'), findsOneWidget);
    expect(find.textContaining('Not on the map'), findsOneWidget);
    await tester.tap(find.text('Commercial Street')); // not this one
    await tester.pump();
    await tester.tap(find.text('Save 3 places'));
    await _settle(tester, '');
    final saved = places.values.where((p) => p.id.startsWith('osm_')).toList();
    expect(saved.length, 3);
    expect(
        saved.every((p) => p.isSaved && p.linkedResourceIds.contains('list')),
        isTrue);

    // Never today or tomorrow, which are called just that.
    final day = const [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
      'Saturday', 'Sunday',
    ][(DateTime.now().weekday + 2) % 7];
    await _pump(tester, const AiAssistantScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    await tester.enterText(
        find.byType(EditableText), "I'm free $day in Tirupati");
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await _settle(tester, '');
    expect(find.text('$day in Tirupati'), findsOneWidget);
    expect(find.text('Open the route'), findsOneWidget);
    expect(find.text('Third Wave Coffee Roasters'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'plan sunday in Pune');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await _settle(tester, '');
    expect(tester.takeException(), isNull);
  });

  testWidgets('places from a reel are one save with it', (tester) async {
    final posts = Hive.box<ResourceModel>('resources');
    final places = Hive.box<PlaceModel>('places');
    final before = places.length;
    unawaited(posts.put(_listPost.id, _listPost));
    PlaceModel spot(int i, {String? post}) => PlaceModel(
        id: 'spot$i',
        name: 'Reel cafe $i',
        category: 'cafe',
        city: 'Bengaluru',
        address: 'Church Street',
        latitude: 12.9 + i / 100,
        longitude: 77.6,
        isSaved: true,
        fromPost: post);
    for (var i = 0; i < 3; i++) {
      unawaited(places.put('spot$i', spot(i, post: 'list')));
    }
    unawaited(places.put('spot9', spot(9))); // saved on its own
    addTearDown(() async {
      await posts.delete('list');
      await places.deleteAll([for (var i = 0; i < 10; i++) 'spot$i']);
    });

    // Nearby: one row, opened by a tap.
    await _pump(tester, const Scaffold(body: LocationFeedScreen()),
        const Size(412, 1600), 1);
    await _settle(tester, '');
    expect(find.textContaining('3 places'), findsOneWidget);
    expect(find.text('Reel cafe 1'), findsNothing);
    expect(find.text('Reel cafe 9'), findsOneWidget);
    await tester.tap(find.text('Top 5 cafes in Bengaluru'));
    await _settle(tester, '');
    expect(find.text('Reel cafe 1'), findsOneWidget);

    // Vault: the reel says what is inside, and takes it along when deleted.
    await _pump(tester, const SearchScreen(), const Size(412, 1600), 1);
    await _settle(tester, '');
    expect(find.text('3 places'), findsOneWidget);
    final context = tester.element(find.text('3 places'));
    deleteWithUndo(context, _listPost);
    await _settle(tester, '');
    expect(find.text('Deleted with its 3 places'), findsOneWidget);
    expect(places.length, before + 1);
    await tester.tap(find.text('Undo'));
    await _settle(tester, '');
    expect(places.length, before + 4);
    expect(find.text('3 places'), findsOneWidget);
  });

  testWidgets('a screenshot becomes places on the map', (tester) async {
    await _pump(tester, _SheetHost(ScreenshotSheet(File('missing.png'))),
        const Size(412, 892), 1);
    await _settle(tester, '');
    expect(find.text('The Rameshwaram Cafe, Indiranagar\nAraku Coffee'),
        findsOneWidget);
    // The person fixes what was misread.
    await tester.enterText(
        find.byType(EditableText).first, 'Araku Coffee\nDyu Art Cafe');
    await tester.tap(find.text('Find them on the map'));
    await _settle(tester, '');
    expect(find.text('2 places'), findsOneWidget);
    expect(find.text('Save 2 places'), findsOneWidget);
  });

  testWidgets('shaking the phone picks a place, unless switched off',
      (tester) async {
    final phone = FakePhone();
    await _pump(tester, const HomeScreen(), const Size(412, 892), 1,
        phone: phone);
    await _settle(tester, '');
    unawaited(Prefs.set(Prefs.noShake, true));
    phone.shaken.add(null);
    await _settle(tester, '');
    expect(find.byType(SurpriseSheet), findsNothing);
    unawaited(Prefs.set(Prefs.noShake, false));
    phone.shaken.add(null);
    await tester.pump(const Duration(milliseconds: 300));
    phone.shaken.add(null); // one at a time
    await _settle(tester, '');
    await _settle(tester, '');
    expect(find.byType(SurpriseSheet), findsOneWidget);
    expect(find.text('Go here!'), findsOneWidget);
    expect(find.text('Take me there'), findsOneWidget);
  });

  testWidgets('Plan my day on Home asks the assistant', (tester) async {
    _forgetCities();
    await _pump(tester, const HomeScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    await tester.tap(find.text('Plan my day').first);
    await _settle(tester, '');
    expect(find.text('Assistant'), findsWidgets);
    expect(find.text('Plan my day'), findsWidgets);
    expect(find.textContaining('Check opening hours'), findsOneWidget);
  });

  testWidgets('cooks step by step, with a timer that keeps running',
      (tester) async {
    final phone = FakePhone();
    await _pump(tester, CookScreen(title: 'Biryani', recipe: _recipe),
        const Size(412, 892), 1,
        phone: phone);
    await _settle(tester, '');
    expect(phone.awake, isTrue);
    await tester.tap(find.text('1 kg chicken'));
    await tester.tap(find.text('Start cooking'));
    await _settle(tester, '');
    await tester.tap(find.text('Next step'));
    await _settle(tester, '');
    expect(find.text('Step 2 of 3'), findsOneWidget);
    await tester.tap(find.text('Start 02:00 timer'));
    await tester.tap(find.text('Next step'));
    await _settle(tester, '');
    expect(find.textContaining('Step 2: 0'), findsOneWidget);
    expect(find.text('Done, enjoy!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(phone.awake, isFalse);
  });

  testWidgets('swiping votes, passes, and celebrates a match', (tester) async {
    final api = FakeSharedApi();
    unawaited(Hive.box<dynamic>('app').delete('passed/goa'));
    await _pump(tester, const SwipeScreen(id: 'goa'), const Size(412, 892), 1,
        shared: api);
    await _settle(tester, '');
    // The page itself does not load; the trip does that before.
    final container = ProviderScope.containerOf(
        tester.element(find.byType(SwipeScreen)),
        listen: false);
    unawaited(container.read(sharedProvider.notifier).refresh());
    await _settle(tester, '');
    Set<String> votes(String id) => {
          for (final i in api.rows.first['shared_items'] as List)
            if (i['id'] == id)
              for (final v in i['shared_votes'] as List) v['user_id'] as String,
        };
    expect(find.text('3 to go'), findsOneWidget);

    // A small pull springs back.
    await tester.drag(
        find.textContaining('Thalassa').last, const Offset(40, 0));
    await _settle(tester, '');
    expect(find.text('3 to go'), findsOneWidget);

    // Ravi and the other friend want Thalassa already: a match.
    await tester.drag(
        find.textContaining('Thalassa').last, const Offset(260, 0));
    await _settle(tester, '');
    await _settle(tester, '');
    expect(votes('ii'), {'b', 'c', 'me'});
    expect(find.text('It\'s a match!'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await _settle(tester, '');

    await tester.drag(find.text('Artjuna').last, const Offset(-260, 0));
    await _settle(tester, '');
    expect(votes('i'), {'b'});
    expect(find.text('1 to go'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('I want this'));
    await _settle(tester, '');
    expect(votes('iii'), {'me'});
    expect(find.text('It\'s a match!'), findsNothing);
    expect(find.text('You voted on everything'), findsOneWidget);
    await tester.tap(find.text('Show skipped again'));
    await _settle(tester, '');
    expect(find.text('1 to go'), findsOneWidget);
  });

  testWidgets('every moment of a story can be drawn', (tester) async {
    await tester.runAsync(() async {
      for (final t in [0.0, 0.1, 0.35, 0.6, 0.85, 1.0]) {
        final frame = await storyFrame(_story, const [null, null, null], t, 2);
        expect((frame.width, frame.height), (720, 1280));
        frame.dispose();
      }
      // One stop, or two in the same spot, must not divide by zero.
      const here = StoryStop('A', LatLng(15, 73));
      for (final stops in [
        [here],
        [here, here]
      ]) {
        (await storyFrame(TripStory('x', stops), const [], 1, 1)).dispose();
      }
    });
  });

  group('shared collections', () {
    test('finds the code in a whole invitation', () {
      final trip = SharedCollection.fromRow(FakeSharedApi().rows.first);
      expect(codeIn(trip.invite), 'ABCDEFGH');
      expect(codeIn(' abcd-efgh '), 'ABCDEFGH');
      expect(codeIn('abcd efgh'), 'ABCDEFGH');
      expect(codeIn('hello'), isNull);
      expect(codeIn('ABCD-EFG1'), isNull); // 1 looks like I
    });

    testWidgets('votes count at once and move an idea up', (tester) async {
      final api = FakeSharedApi();
      await _pump(
          tester, const SharedScreen(id: 'goa'), const Size(412, 1400), 1,
          shared: api);
      await _settle(tester, '');
      double top(String text) =>
          tester.getTopLeft(find.textContaining(text)).dy;
      expect(top('Thalassa'), lessThan(top('Artjuna')));
      expect(find.text('Top pick'), findsOneWidget);

      final vote = find.bySemanticsLabel(RegExp('^Vote for What to pack'));
      await tester.tap(vote);
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Take back your vote for What')),
          findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^Vote for Artjuna')));
      await _settle(tester, '');
      await tester.tap(find.bySemanticsLabel(RegExp('^Vote for Thalassa')));
      await _settle(tester, '');
      expect(top('Thalassa'), lessThan(top('Artjuna')));

      // Without internet the vote goes back to what the server has.
      api.offline = true;
      await tester.tap(
          find.bySemanticsLabel(RegExp('^Take back your vote for Artjuna')));
      await _settle(tester, '');
      expect(find.textContaining('Check your internet'), findsOneWidget);
      api.offline = false;
      await tester.pump(const Duration(seconds: 9)); // asks again by itself
      await _settle(tester, '');
      expect(find.bySemanticsLabel(RegExp('^Take back your vote for Artjuna')),
          findsOneWidget);
    });

    testWidgets('a friend\'s change appears by itself', (tester) async {
      final api = FakeSharedApi();
      await _pump(
          tester, const SharedScreen(id: 'goa'), const Size(412, 1400), 1,
          shared: api);
      await _settle(tester, '');
      await api.add('goa', [
        {'key': 'k', 'title': 'Chapora Fort'}
      ]);
      expect(find.text('Chapora Fort'), findsNothing);
      await tester.pump(const Duration(seconds: 9));
      await _settle(tester, '');
      expect(find.text('Chapora Fort'), findsOneWidget);
      await api.delete('goa');
      await tester.pump(const Duration(seconds: 9));
      await _settle(tester, '');
      expect(find.text('Not here any more'), findsOneWidget);
    });

    testWidgets('creates one, joins one, and removes somebody', (tester) async {
      final api = FakeSharedApi();
      Future<void> start() async {
        await _pump(tester, const _SheetHost(StartSharedSheet()),
            const Size(412, 892), 1,
            shared: api);
        await _settle(tester, '');
      }

      await start();
      await tester.enterText(find.byType(EditableText), 'Coorg');
      await tester.tap(find.text('Create'));
      await _settle(tester, '');
      expect(find.byType(SharedScreen), findsOneWidget);
      expect(find.text('Coorg'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await start();
      await tester.tap(find.text('Join').first);
      await _settle(tester, '');
      await tester.enterText(find.byType(EditableText), 'AAAA-AAAA');
      await tester.tap(find.text('Join').last);
      await _settle(tester, '');
      expect(
          find.textContaining('No collection has that code'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'code: JKLM-NPQR');
      await tester.tap(find.text('Join').last);
      await _settle(tester, '');
      expect(find.text('Weekend with the whole college group'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pump(
          tester, const _SheetHost(PeopleSheet('goa')), const Size(412, 892), 1,
          shared: api);
      await _settle(tester, '');
      final remove = find.bySemanticsLabel('Remove Ravi');
      await tester.tap(remove);
      await _settle(tester, '');
      expect(find.text('Ravi'), findsOneWidget, reason: 'asks first');
      await tester.tap(remove);
      await _settle(tester, '');
      expect(find.text('Ravi'), findsNothing);
      await tester.tap(find.text('Delete for everyone'));
      await _settle(tester, '');
      expect(api.rows.any((r) => r['id'] == 'goa'), isTrue);
      await tester.tap(find.text('Tap again to be sure'));
      await _settle(tester, '');
      expect(api.rows.any((r) => r['id'] == 'goa'), isFalse);
    });

    test('a reel adds all its places at once', () {
      final place = defaultCuratedPlaces.first;
      final from = PlaceModel(
          id: 'p',
          name: 'P',
          category: 'cafe',
          city: 'Goa',
          address: '',
          latitude: 1,
          longitude: 2,
          imageUrl: 'file:///x',
          fromPost: 'list');
      final rows = rowsOf(_listPost, [place, from]);
      expect(rows.single['from_title'], 'Top 5 cafes in Bengaluru');
      expect(rows.single['image_url'], ''); // only web pictures are shared
      expect(rowsOf(_listPost, [place]).single['url'], _listPost.url);
    });
  });

  testWidgets('plans a city with nothing saved, and remembers it',
      (tester) async {
    _forgetCities();
    await _pump(tester, const AiAssistantScreen(), const Size(412, 892), 1);
    await _settle(tester, '');
    Future<void> say(String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await _settle(tester, '');
      // A plan is taller than the screen and still opens at its beginning.
      final reply = find.textContaining('Check opening hours').hitTestable();
      expect(reply, findsOneWidget);
      expect(find.textContaining(RegExp(r'^Tomorrow in ')).hitTestable(),
          findsOneWidget);
    }

    await say('plan tomorrow in Hyderabad');
    expect(find.text('Tomorrow in Hyderabad'), findsOneWidget);
    expect(find.textContaining('no saved places in Hyderabad'), findsOneWidget);
    expect(find.textContaining('New'), findsWidgets);
    await say('i am free in tomorrow');
    expect(find.textContaining('no saved places in Tomorrow'), findsNothing);
    expect(find.text('Tomorrow in Hyderabad'), findsWidgets);
    await say('plan tomorrow near me');
    expect(find.text('Tomorrow in Thiruvananthapuram'), findsOneWidget);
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
    {AdminApi? api, SharedApi? shared, Phone? phone}) async {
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
      sharedApiProvider.overrideWithValue(shared ?? FakeSharedApi()),
      phoneProvider.overrideWithValue(phone ?? FakePhone()),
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

/// Sample cities other tests left behind have no sights.
void _forgetCities() {
  final app = Hive.box<dynamic>('app');
  unawaited(app.deleteAll(
      app.keys.where((k) => '$k'.startsWith('explore/')).toList()));
}

Future<void> _settle(WidgetTester tester, String name) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await shoot(tester, name);
}

Future<void> shoot(WidgetTester tester, String name) async {}

final _recipe = readRecipe('Ingredients:\n1 kg chicken\n2 cups basmati rice, '
    'washed and soaked for a while\nMethod:\n1. Marinate the chicken with '
    'yoghurt and spices for 1 hour\n2. Boil the rice for 2 minutes\n'
    '3. Layer everything and cook')!;
const _story = TripStory('Goa with the whole college group', [
  StoryStop('Artjuna', LatLng(15.58, 73.74)),
  StoryStop('Thalassa, the one with the sunset', LatLng(15.61, 73.73)),
  StoryStop('Chapora Fort', LatLng(15.60, 73.76)),
]);

/// A phone that hears shakes and reads the same screenshot every time.
class FakePhone extends Phone {
  final shaken = StreamController<void>.broadcast(sync: true);
  final frames = <int>[];
  bool awake = false;
  int dings = 0;
  bool videoWorks = true;

  @override
  bool get supported => true;
  @override
  Stream<void> get shakes => shaken.stream;
  @override
  Future<String> readText(File picture) async =>
      'Best cafes in Bengaluru\n1. The Rameshwaram Cafe, Indiranagar\n2. Araku Coffee';
  @override
  Future<void> keepAwake(bool on) async => awake = on;
  @override
  Future<void> ding() async => dings++;
}

/// Behaves like the server: 'me' owns one trip and is a guest in another.
class FakeSharedApi extends SharedApi {
  bool offline = false;
  int _made = 0;

  Map<String, dynamic> _item(String id, String title, List<String> votes,
          {String by = 'b', bool link = false, String from = ''}) =>
      {
        'id': id,
        'added_by': by,
        'key': 'key_$id',
        'title': title,
        'category': link ? '' : 'cafe',
        'city': link ? '' : 'Goa',
        'address': link ? '' : 'Anjuna Beach Road, Anjuna',
        'latitude': link ? null : 15.57 + id.length / 50,
        'longitude': link ? null : 73.74 + title.length / 900,
        'url': link ? 'https://a.com/$id' : '',
        'image_url': '',
        'from_title': from,
        'created_at': '2026-12-0${id.length}T10:00:00Z',
        'shared_votes': [
          for (final v in votes) {'user_id': v},
        ],
      };

  late final rows = <Map<String, dynamic>>[
    {
      'id': 'goa',
      'name': 'Goa trip',
      'owner_id': 'me',
      'code': 'ABCDEFGH',
      'shared_members': [
        {'user_id': 'b', 'name': 'Ravi', 'joined_at': '2026-12-02'},
        {'user_id': 'me', 'name': 'Asha', 'joined_at': '2026-12-01'},
        {
          'user_id': 'c',
          'name': 'A friend with quite a long name here',
          'joined_at': '2026-12-03'
        },
      ],
      'shared_items': [
        _item('i', 'Artjuna', ['b'], from: 'Top 5 cafes in Goa'),
        _item('ii', 'Thalassa, the one with the sunset and the long name',
            ['b', 'c']),
        _item('iii', 'What to pack for Goa', [], by: 'me', link: true),
      ],
    },
    {
      'id': 'new',
      'name': 'Weekend with the whole college group',
      'owner_id': 'b',
      'code': 'JKLMNPQR',
      'shared_members': [
        {'user_id': 'b', 'name': 'Ravi', 'joined_at': '2026-12-02'},
        {'user_id': 'me', 'name': 'Asha', 'joined_at': '2026-12-03'},
      ],
      'shared_items': <Map<String, dynamic>>[],
    },
  ];

  Map<String, dynamic> _of(String id) => rows.firstWhere((r) => r['id'] == id);
  void _online() => offline ? throw Exception('offline') : null;

  @override
  String? get me => 'me';
  @override
  Future<List<dynamic>> load() async {
    _online();
    return jsonDecode(jsonEncode(rows)) as List;
  }

  @override
  Future<String> create(String name) async {
    _online();
    final id = 'made${_made++}';
    rows.add({
      ..._of('new'),
      'id': id,
      'name': name,
      'owner_id': 'me',
      'shared_items': <Map<String, dynamic>>[],
    });
    return id;
  }

  @override
  Future<String> join(String code) async =>
      code == 'JKLMNPQR' ? 'new' : 'wrong';
  @override
  Future<void> add(String collection, List<Map<String, Object?>> added) async {
    _online();
    final items = _of(collection)['shared_items'] as List;
    for (final r in added) {
      if (items.any((i) => i['key'] == r['key'])) continue;
      items.add({..._item('n${items.length}', 'x', [], by: 'me'), ...r});
    }
  }

  @override
  Future<void> removeItem(String id) async {
    for (final r in rows) {
      (r['shared_items'] as List).removeWhere((i) => i['id'] == id);
    }
  }

  @override
  Future<void> vote(String item, bool on) async {
    _online();
    for (final r in rows) {
      for (final i in r['shared_items'] as List) {
        if (i['id'] != item) continue;
        (i['shared_votes'] as List).removeWhere((v) => v['user_id'] == 'me');
        if (on) (i['shared_votes'] as List).add({'user_id': 'me'});
      }
    }
  }

  @override
  Future<void> rename(String id, String name) async => _of(id)['name'] = name;
  @override
  Future<void> delete(String id) async => rows.remove(_of(id));
  @override
  Future<void> removeMember(String id, String user) async => user == 'me'
      ? rows.remove(_of(id))
      : (_of(id)['shared_members'] as List)
          .removeWhere((m) => m['user_id'] == user);
}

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

final _listPost = _r('list', 'col_food', 'https://www.instagram.com/reel/list',
    'Top 5 cafes in Bengaluru',
    description: '1. The Rameshwaram Cafe, Indiranagar\n'
        '2. Third Wave Coffee Roasters\n3. A cafe nobody mapped\n'
        '4. Cubbon Park Weekend Market near MG Road\n5. Commercial Street');

class _FakePlaces extends CityPlaces {
  @override
  Future<PlaceModel?> named(String name, City near,
      {String area = '',
      String kind = 'experience',
      double within = 150000}) async {
    if (name.contains('nobody')) return null;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return PlaceModel(
        id: 'osm_$name',
        name: name,
        category: kind,
        city: near.name,
        address: 'Church Street, Ashokanagar, ${near.name}',
        latitude: 13.63 + name.length / 1000,
        longitude: 79.42 + name.length / 2000,
        priceLevel: '',
        rating: 0);
  }

  @override
  Future<City?> cityAt(double latitude, double longitude) async =>
      City('Thiruvananthapuram', 'Kerala', latitude, longitude, auto: true);

  @override
  Future<List<PlaceModel>> load(City city,
          {bool sights = false, void Function()? onGap}) async =>
      sights
          ? [
              for (final (i, n) in const [
                'Charminar',
                'Salar Jung Museum',
                'Chowmahalla Palace',
                'Laad Bazaar'
              ].indexed)
                PlaceModel(
                    id: 'wiki_$i',
                    name: n,
                    category: 'experience',
                    city: city.name,
                    address: 'Monument in India',
                    latitude: city.latitude + i * i / 200,
                    longitude: city.longitude + i / 90,
                    priceLevel: '',
                    rating: 0),
            ]
          : defaultCuratedPlaces;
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
        String description = '',
        List<String>? tags,
        String? place,
        String? state}) =>
    ResourceModel(
      id: id,
      collectionId: col,
      url: url,
      title: title,
      description: description,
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
