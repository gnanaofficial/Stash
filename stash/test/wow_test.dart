import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/services/map_spots.dart';
import 'package:stash/core/services/phone.dart';
import 'package:stash/core/services/recipe.dart';
import 'package:stash/core/services/reel_places.dart';
import 'package:stash/features/cook/cook_screen.dart';
import 'package:stash/features/explore/surprise_sheet.dart';
import 'package:stash/features/story/story_painter.dart';

({String text, int left, int top, int bottom}) _line(
        String text, int left, int top) =>
    (text: text, left: left, top: top, bottom: top + 40);

PlaceModel _place(String id, double north,
        {bool visited = false, bool saved = true}) =>
    PlaceModel(
        id: id,
        name: id,
        category: 'cafe',
        city: 'Hyderabad',
        address: '',
        latitude: 17.4 + north,
        longitude: 78.47,
        isSaved: saved,
        isVisited: visited);

void main() {
  group('screenshots', () {
    test('lines are put back in reading order', () {
      expect(
        inReadingOrder([
          _line('Dyu Art Cafe', 90, 210),
          _line('Top cafes in Bengaluru', 20, 20),
          _line('2.', 20, 214),
          _line('Araku Coffee', 90, 102),
          _line('1.', 20, 100),
        ]),
        'Top cafes in Bengaluru\n1. Araku Coffee\n2. Dyu Art Cafe',
      );
      expect(inReadingOrder([]), '');
    });

    test('a list in a picture gives its names and city', () {
      final found = namesInScreenshot('9:41\nReels\nTop cafes in Bengaluru\n'
          '1. Araku Coffee, Indiranagar\n2. Dyu Art Cafe\n1,204 likes\nReply');
      expect(found.names, ['Araku Coffee, Indiranagar', 'Dyu Art Cafe']);
      expect(found.city, 'Bengaluru');
    });

    test('a chat or map card gives its names without the buttons', () {
      final found = namesInScreenshot('12:45  87%\nRavi Kumar\nonline\n'
          'Cafe Bahar, Basheerbagh\n4.2 (18,000)\nDirections\nCall\nShare\n'
          'Open until 11 pm\nhyderabad\n2.4 km\nType a message');
      expect(found.names, contains('Cafe Bahar, Basheerbagh'));
      expect(found.city, 'Hyderabad');
      for (final wrong in ['Directions', 'Call', 'Share', 'online']) {
        expect(found.names, isNot(contains(wrong)));
      }
      expect(namesInScreenshot('').names, isEmpty);
      expect(namesInScreenshot('10:30\n55%\nok').names, isEmpty);
    });

    test('a corrected line keeps its area and city', () {
      expect('${placeFromLine('Cafe Bahar, Basheerbagh', 'Hyderabad')}',
          'Cafe Bahar | Basheerbagh | Hyderabad');
      expect('${placeFromLine('Toit, Pune', 'Hyderabad')}', 'Toit | Pune');
      expect(placeFromLine('  ', 'Hyderabad'), isNull);
    });
  });

  group('recipes', () {
    test('reads ingredients, steps and timers', () {
      final r = readRecipe('Hyderabadi chicken biryani \u{1F525}\n\n'
          'Ingredients:\n- 1 kg chicken\n- 2 cups basmati rice\n\u2022 2 tbsp ghee\n\n'
          'Method:\n1. Marinate the chicken for 1 hour\n'
          '2. Boil the rice for 8-10 minutes\n3) Layer and cook on low, 25 mins\n'
          'Save this for later!\n#biryani #food')!;
      expect(r.ingredients,
          ['1 kg chicken', '2 cups basmati rice', '2 tbsp ghee']);
      expect(r.steps.map((s) => s.text), [
        'Marinate the chicken for 1 hour',
        'Boil the rice for 8-10 minutes',
        'Layer and cook on low, 25 mins',
      ]);
      expect(r.steps.map((s) => s.timer), const [
        Duration(hours: 1),
        Duration(minutes: 8),
        Duration(minutes: 25),
      ]);
    });

    test('reads a caption joined into one line, and steps without numbers', () {
      final joined = readRecipe(
          'Easy pasta. Ingredients: 200 grams pasta, 2 tbsp '
          'oil, garlic Method: 1. Boil the pasta 2. Fry the garlic 3. Mix')!;
      expect(joined.ingredients, ['200 grams pasta', '2 tbsp oil', 'garlic']);
      expect(joined.steps.map((s) => s.text),
          ['Boil the pasta', 'Fry the garlic', 'Mix']);
      final plain = readRecipe('Ingredients\n1 cup milk\n2 tsp tea\n\n'
          'Steps\nBoil the milk\nAdd tea and simmer for 30 seconds')!;
      expect(plain.steps.last.timer, const Duration(seconds: 30));
    });

    test('ignores posts that are not recipes', () {
      for (final text in [
        'Top cafes in Pune\n1. Toit\n2. Effingut',
        'I love to fry and boil things, more soon',
        'Best biryani! Ingredients in my bio, cups of love',
        '',
      ]) {
        expect(readRecipe(text), isNull, reason: text);
      }
      final post = ResourceModel(
          id: 'x',
          collectionId: 'c',
          url: 'https://a.com',
          title: 'Street food in Delhi',
          createdAt: DateTime(2026));
      expect(recipeIn(post), isNull);
    });

    test('clock', () {
      expect(clock(const Duration(minutes: 8)), '08:00');
      expect(clock(const Duration(hours: 1, seconds: 5)), '1:00:05');
      expect(timerIn('Add 2 eggs'), isNull);
    });
  });

  test('a surprise comes from the closest circle, new places first', () {
    const me = LatLng(17.4, 78.47);
    List<String> pool(List<PlaceModel> places, [LatLng? at = me]) => [
          for (final s in surprisePool(buildSpots(const [], places), at))
            s.name,
        ];
    expect(pool([_place('near', 0.01), _place('far', 0.1)]), ['near']);
    expect(pool([_place('seen', 0.01, visited: true), _place('far', 0.1)]),
        ['far']);
    expect(pool([_place('seen', 0.01, visited: true)]), ['seen']);
    expect(pool([_place('other city', 3)]), isEmpty);
    expect(pool([_place('other city', 3)], null), ['other city']);
  });

  test('a trip story goes from stop to nearest stop, eight at most', () {
    final story = TripStory.nearest('Goa', [
      const StoryStop('a', LatLng(15, 73)),
      const StoryStop('c', LatLng(15.2, 73)),
      const StoryStop('b', LatLng(15.1, 73)),
    ]);
    expect(story.stops.map((s) => s.name), ['a', 'b', 'c']);
    expect(story.km, closeTo(22, 1));
    expect(
        TripStory.nearest('x', [
          for (var i = 0; i < 12; i++) StoryStop('$i', LatLng(15 + i / 10, 73)),
        ]).stops.length,
        8);
  });
}
