import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/providers/app_providers.dart';
import 'package:stash/core/services/ai_assistant_service.dart';
import 'package:stash/core/services/auto_file.dart';
import 'package:stash/core/services/link_intake.dart';
import 'package:stash/core/services/link_parser.dart';
import 'package:stash/core/services/link_preview_service.dart';
import 'package:stash/core/services/page_reader.dart';
import 'package:stash/core/services/place_finder.dart';

http.Response _page(String title) =>
    http.Response('<html><head><title>$title</title></head></html>', 200,
        headers: {'content-type': 'text/html; charset=utf-8'});

void main() {
  group('links', () {
    test('finds every link and drops tracking, punctuation and repeats', () {
      expect(
        extractUrls('see https://a.com/x?utm_source=ig&id=2, www.b.org. '
            'and (https://a.com/x?id=2) mail me@c.com or github.com/x/y!'),
        ['https://a.com/x?id=2', 'https://www.b.org', 'https://github.com/x/y'],
      );
      expect(normalizeUrl('https://en.wikipedia.org/wiki/Dart_(language)'),
          'https://en.wikipedia.org/wiki/Dart_(language)');
      expect(textWithoutUrls('try this https://a.com now'), 'try this now');
      expect(extractUrls('no links here. ok'), isEmpty);
    });

    test('treats different forms of one page as the same', () {
      final key = linkKey('https://www.youtube.com/watch?v=abc123&t=4');
      expect(linkKey('https://youtu.be/abc123?si=zzz'), key);
      expect(linkKey('https://m.youtube.com/shorts/abc123'), key);
      expect(linkKey('http://www.a.com/p/'), linkKey('https://a.com/p'));
      expect(linkKey('https://a.com/p?x=1'), isNot(linkKey('https://a.com/p')));
    });

    test('does not mistake netflix.com for x.com', () {
      expect(ResourceModel.detectSource('https://netflix.com/t'), 'web');
      expect(ResourceModel.detectSource('https://x.com/a/status/1'), 'x');
    });
  });

  group('browser', () {
    test('reads the page answer Android returns, text inside text', () {
      final info = PageInfo.parse(
          r'"{\"page\":\"Instagram\",\"title\":\"A on Instagram: \\\"Hi\\\"\",\"image\":\"\"}"')!;
      expect(info.title, 'A on Instagram: "Hi"');
      expect(info.notFound, isFalse);
      expect(PageInfo.parse('{"page":"Page not found","title":""}')!.notFound,
          isTrue);
      expect(PageInfo.parse('{"page":"Instagram","title":""}'), isNull);
      expect(PageInfo.parse('null'), isNull);
      expect(PageInfo.parse('oops'), isNull);
    });

    test('only opens web pages', () {
      expect(isWebLink('https://a.com'), isTrue);
      for (final bad in [
        'intent://x',
        'javascript:alert(1)',
        'file:///a',
        ''
      ]) {
        expect(isWebLink(bad), isFalse, reason: bad);
      }
    });

    test('a post without words still gets a sensible title', () {
      final p = previewFromPage('https://www.instagram.com/p/1',
          const PageInfo(title: 'Asha K on Instagram: "\u2728"', image: 'x'));
      expect(p.title, 'Asha K on Instagram');
      expect(p.thumbnailUrl, isEmpty);
    });
  });

  group('places', () {
    test('reads marked places and ignores calls to action', () {
      expect(
          placeHints('Yum!\n\u{1F4CD}: Cafe Bahar, Basheerbagh \u{1F525}\nhyd'),
          ['Cafe Bahar, Basheerbagh']);
      expect(placeHints('Location - Ram Ki Bandi, Hyderabad @foodie'),
          ['Ram Ki Bandi, Hyderabad', 'Hyderabad']);
      expect(placeHints('\u{1F4CD} link in bio'), isEmpty);
    });

    test('a city counts only when the post is about going somewhere', () {
      expect(placeHints('RCB win in Bangalore'), isEmpty);
      expect(placeHints('Street food #bangalorefood', aboutPlaces: true),
          ['Bengaluru']);
      expect(placeHints('verbalise your goals', aboutPlaces: true), isEmpty);
    });

    test('reads Google Maps links', () {
      final pin = mapsPlace(
          'https://www.google.com/maps/place/Charminar/@17.1,78.1,17z/data=!3d17.3616!4d78.4747')!;
      expect((pin.name, pin.latitude, pin.longitude),
          ('Charminar', 17.3616, 78.4747));
      expect(mapsPlace('https://maps.google.com/?q=Golconda+Fort')!.name,
          'Golconda Fort');
      expect(mapsPlace('https://www.google.com/search?q=dosa'), isNull);
      expect(mapsPlace('https://notgoogle.com/maps/place/X'), isNull);
    });
  });

  group('filing', () {
    String? file(String url, String title) =>
        autoFile(url: url, title: title, collections: defaultCollections)
            .collectionId;

    test('picks the fitting collection', () {
      expect(file('https://github.com/a/b', 'a/b'), 'col_github');
      expect(
          file('https://instagram.com/reel/1', 'Best dosa recipe'), 'col_food');
      expect(file('https://a.com', 'Figma UI kit for designers'), 'col_design');
      expect(file('https://a.com', 'Python tutorial for beginners'), isNotNull);
    });

    test('knows every kind of Instagram post link, and map links', () {
      for (final path in [
        'reel/1/',
        'p/1/',
        'asha/reel/1/',
        'share/reel/1/',
        'share/1/'
      ]) {
        final filed = autoFile(
            url: 'https://www.instagram.com/$path',
            title: 'Hi',
            collections: defaultCollections);
        expect(filed.all, ['col_reels'], reason: path);
      }
      expect(ResourceModel.detectType('https://www.instagram.com/asha/'),
          ResourceType.link);
      expect(file('https://www.google.com/maps/place/Charminar/', 'Charminar'),
          'col_food');
    });

    test('leaves unclear items alone and does not match inside words', () {
      expect(file('https://a.com', 'Quarterly weather report'), isNull);
      // "digital" contains "git", "build" contains "ui".
      expect(file('https://a.com', 'Digital buildings'), isNull);
    });
  });

  group('intake', () {
    late Directory dir;
    late ProviderContainer container;
    var online = true;
    var failures = 0;
    var slow = false;
    final pages = <String, PageInfo>{};

    setUpAll(() {
      Hive.registerAdapter(CollectionModelAdapter());
      Hive.registerAdapter(ResourceTypeAdapter());
      Hive.registerAdapter(ResourceModelAdapter());
    });

    setUp(() async {
      online = true;
      failures = 0;
      slow = false;
      pages.clear();
      dir = Directory.systemTemp.createTempSync('stash_intake');
      Hive.init(dir.path);
      await Hive.openBox<CollectionModel>('collections');
      await Hive.openBox<ResourceModel>('resources');
      await Hive.openBox<dynamic>('app');
      final client = MockClient((request) async {
        if (!online) throw const SocketException('offline');
        if (slow) throw TimeoutException('slow');
        if (failures-- > 0) throw const SocketException('flaky');
        final url = request.url;
        if (url.path == '/oembed') {
          return url.queryParameters['url']!.endsWith('gone')
              ? http.Response('Bad Request', 400)
              : http.Response(
                  '{"title":"Dosa recipe","author_name":"Chef","thumbnail_url":"https://i/1.jpg"}',
                  200);
        }
        return switch (url.host) {
          'github.com' => _page('flutter: UI toolkit repo'),
          'dead.com' => http.Response('', 404),
          'nowhere.com' => throw const SocketException('no such host'),
          'www.instagram.com' => _page('Instagram'),
          'busy.com' => http.Response('', 503),
          _ => _page('Weather report'),
        };
      });
      container = ProviderContainer(overrides: [
        geocoderProvider.overrideWithValue((place) async => switch (place) {
              'Taj Mahal Hotel, Abids, Hyderabad' => (17.39, 78.47),
              'Hyderabad' => (17.38, 78.48),
              _ => null,
            }),
        linkPreviewProvider.overrideWithValue(LinkPreviewService.withClient(
            client: client,
            isOnline: () async => online,
            browser: (url) async => pages[url])),
      ]);
    });

    tearDown(() async {
      container.dispose();
      await Hive.close();
      dir.deleteSync(recursive: true);
    });

    Future<List<IntakeResult>> send(String text) =>
        container.read(linkIntakeProvider).addFromText(text);
    List<ResourceModel> saved() => container.read(resourcesProvider);

    test('saves a good link with title, note, tags and collection', () async {
      final r = (await send('weekend plan https://youtu.be/ok1')).single;
      expect(r.outcome, IntakeOutcome.saved);
      expect(saved().single.title, 'Dosa recipe');
      expect(saved().single.notes, 'weekend plan');
      expect(saved().single.collectionId, 'col_food');
      expect(saved().single.processingState, 'organized');
      expect(saved().single.tags, containsAll(['video', 'food']));
    });

    test('never saves a broken link', () async {
      final results = await send(
          'https://dead.com/a https://nowhere.com https://youtu.be/gone');
      expect(results.map((r) => r.outcome), everyElement(IntakeOutcome.broken));
      expect(results.map((r) => r.reason), everyElement(isNotEmpty));
      expect(saved(), isEmpty);
    });

    test('says so when a site hides whether the link is real', () async {
      final results =
          await send('https://www.instagram.com/reel/abc https://busy.com/a');
      expect(results.map((r) => r.outcome),
          everyElement(IntakeOutcome.savedUnconfirmed));
      expect(
          saved().map((r) => r.processingState), everyElement('needs_review'));
      expect(saved().map((r) => r.title), contains('Instagram reel'));
    });

    test('uses what a real browser sees for Instagram', () async {
      const reel = 'https://www.instagram.com/reel/real';
      const gone = 'https://www.instagram.com/share/gone';
      pages[reel] = const PageInfo(
          title:
              'Asha K on Instagram: "\u2728\nCrispy dosa recipe #breakfast\nSoak rice first"',
          image: 'https://cdn.example/1.jpg');
      pages[gone] = const PageInfo(notFound: true);
      final results = await send('$reel $gone');
      expect(results.map((r) => r.outcome),
          [IntakeOutcome.saved, IntakeOutcome.broken]);
      final item = saved().single;
      expect(item.title, 'Crispy dosa recipe #breakfast');
      expect(item.description, contains('By Asha K'));
      expect(item.thumbnailUrl, 'https://cdn.example/1.jpg');
      expect(item.collectionId, 'col_food');
      expect(item.tags, containsAll(['reel', 'food', 'breakfast']));
    });

    test('files by topic and by kind of site', () async {
      await send('https://youtu.be/ok1');
      expect(saved().single.collectionIds, ['col_food', 'col_youtube']);
      pages['https://www.instagram.com/reel/x'] =
          const PageInfo(title: 'A on Instagram: "Just vibes"');
      await send('https://www.instagram.com/reel/x');
      final reel = saved().firstWhere((r) => r.source == 'instagram');
      expect(reel.collectionIds, ['col_reels']);
      expect(reel.processingState, 'organized');
    });

    test('a site collection the user deleted stays deleted', () async {
      container.read(collectionsProvider);
      await container
          .read(collectionsProvider.notifier)
          .deleteCollection('col_youtube');
      await send('https://youtu.be/ok1');
      expect(saved().single.collectionIds, ['col_food']);
    });

    test('puts a food reel on the map from its caption', () async {
      const url = 'https://www.instagram.com/reel/map';
      pages[url] = const PageInfo(
          title: 'A on Instagram: "Best dosa in town\n'
              '\u{1F4CD} Taj Mahal Hotel, Abids #hyderabad\nFollow for more"');
      await send(url);
      expect(saved().single.locationName, 'Taj Mahal Hotel, Abids, Hyderabad');
      expect(saved().single.latitude, 17.39);
    });

    test('updates items saved by an older version once', () async {
      container.read(collectionsProvider);
      final old = ResourceModel(
          id: 'old',
          collectionId: 'col_unsorted',
          url: 'https://youtube.com/shorts/1',
          title: 'Biryani in Hyderabad',
          type: ResourceType.reel,
          source: 'youtube',
          createdAt: DateTime(2026),
          processingState: 'needs_review');
      await container.read(resourcesProvider.notifier).addResource(old);
      await container.read(linkIntakeProvider).updateOldItems();
      final item = saved().single;
      expect(item.collectionIds, ['col_food', 'col_youtube', 'col_reels']);
      expect(item.processingState, 'organized');
      expect(item.locationName, 'Hyderabad');

      await container
          .read(resourcesProvider.notifier)
          .moveToCollection('old', 'col_design');
      await container.read(linkIntakeProvider).updateOldItems();
      expect(saved().single.collectionIds, ['col_design']);
    });

    test('does not save the same page twice', () async {
      await send('https://youtu.be/ok1');
      final again =
          await send('https://www.youtube.com/watch?v=ok1&utm_source=x');
      expect(again.single.outcome, IntakeOutcome.duplicate);
      expect(saved().length, 1);
    });

    test('puts unclear items in Unsorted', () async {
      await send('https://news.com/a');
      expect(saved().single.collectionId, unsortedId);
      expect(container.read(collectionsProvider).map((c) => c.id),
          contains(unsortedId));
    });

    test('saves offline and finishes the job once online', () async {
      online = false;
      final r = (await send('https://github.com/flutter/flutter')).single;
      expect(r.outcome, IntakeOutcome.savedOffline);
      expect(saved().single.processingState, 'pending');

      online = true;
      await container.read(linkIntakeProvider).recheckPending();
      expect(saved().single.title, 'flutter: UI toolkit repo');
      expect(saved().single.collectionId, 'col_github');
      expect(saved().single.processingState, 'organized');
    });

    test('a timeout is retried later, not treated as final', () async {
      slow = true;
      await send('https://github.com/flutter/flutter');
      await container.read(linkIntakeProvider).recheckPending();
      expect(saved().single.processingState, 'pending');
      slow = false;
      await container.read(linkIntakeProvider).recheckPending();
      expect(saved().single.processingState, 'organized');
    });

    test('one failed lookup does not make a link broken', () async {
      failures = 1;
      final r = (await send('https://github.com/flutter/flutter')).single;
      expect(r.outcome, IntakeOutcome.saved);
    });

    test('deleting a collection keeps its items', () async {
      await send('https://youtu.be/ok1');
      await container
          .read(collectionsProvider.notifier)
          .deleteCollection('col_food');
      expect(saved().single.collectionIds, ['col_youtube']);
      await container
          .read(collectionsProvider.notifier)
          .deleteCollection('col_youtube');
      expect(saved().single.collectionId, unsortedId);
      expect(container.read(collectionsProvider).map((c) => c.id),
          isNot(contains('col_food')));
    });
  });

  group('chatbot', () {
    final now = DateTime(2026, 6, 10, 12); // a Wednesday
    late List<ResourceModel> items;
    late AiToolRegistry bot;
    final made = <String>[];

    setUp(() {
      ResourceModel r(String id, String url, String title, int day,
              {String col = 'col_design', String state = 'organized'}) =>
          ResourceModel(
            id: id,
            collectionId: col,
            url: url,
            title: title,
            source: ResourceModel.detectSource(url),
            type: ResourceModel.detectType(url),
            createdAt: DateTime(2026, 6, day),
            processingState: state,
          );
      items = [
        r('gh', 'https://github.com/a/b', 'flutter engine', 9,
            col: 'col_github'),
        r('dosa', 'https://instagram.com/reel/1', 'Dosa crawl', 8,
            col: 'col_food'),
        r('talk', 'https://youtube.com/watch?v=1', 'Calm interfaces talk', 2),
        r('new', 'https://a.com', 'Pasta recipe for dinner', 1,
            col: unsortedId, state: 'needs_review'),
      ];
      bot = AiToolRegistry(
        getResources: () => items,
        getCollections: () => defaultCollections,
        linkResourceToCollection: (r, c) async =>
            items.firstWhere((i) => i.id == r).collectionId = c,
        deleteResource: (id) async => items.removeWhere((i) => i.id == id),
        createCollection: (name) async => made.add(name),
      );
    });

    Future<AiAssistantResponse> ask(String q) => bot.processQuery(q, now: now);
    Future<List<String>> found(String q) async =>
        (await ask(q)).matchingResources.map((r) => r.id).toList();

    test('finds things asked for in plain words', () async {
      expect(await found('Show GitHub links'), ['gh']);
      expect(await found('find my food reels'), ['dosa']);
      expect(await found('what did I save this week?'), ['gh', 'dosa']);
      expect(await found('videos from last week'), ['talk']);
      expect(await found('videos from yesterday'), isEmpty);
      expect(await found('recipes'), ['new']);
      expect(await found('Latest saves'), ['gh', 'dosa', 'talk', 'new']);
      expect(
          (await ask('how many reels do I have')).message, contains('1 item'));
    });

    test('changes nothing until confirmed', () async {
      final del = await ask('delete dosa crawl');
      expect(del.proposal!.targetResourceIds, ['dosa']);
      expect(items.length, 4);
      await bot.executeProposal(del.proposal!);
      expect(items.map((i) => i.id), isNot(contains('dosa')));

      final move = await ask('move flutter to ui inspiration');
      await bot.executeProposal(move.proposal!);
      expect(items.first.collectionId, 'col_design');

      final sort = await ask('sort my inbox');
      await bot.executeProposal(sort.proposal!);
      expect(items.last.collectionId, 'col_food');
    });

    test('refuses vague deletes', () async {
      for (final q in [
        'delete everything',
        'delete all',
        'remove it',
        'delete dosa pizza'
      ]) {
        expect((await ask(q)).proposal, isNull, reason: q);
      }
    });

    test('creates collections and explains itself', () async {
      await ask('create a new collection called Travel');
      expect(made, ['Travel']);
      expect((await ask('help')).message, AiToolRegistry.help);
    });
  });
}
