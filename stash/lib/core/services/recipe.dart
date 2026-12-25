import '../models/resource.dart';

class RecipeStep {
  final String text;

  /// How long to wait, when the step says so.
  final Duration? timer;
  const RecipeStep(this.text, this.timer);
}

class Recipe {
  final List<String> ingredients;
  final List<RecipeStep> steps;
  const Recipe(this.ingredients, this.steps);
}

final _read = Expando<(String, Recipe?)>();

/// The recipe written in a saved post, or null.
Recipe? recipeIn(ResourceModel r) {
  final all = '${r.notes}\n${r.description}\n${r.title}';
  final before = _read[r];
  if (before != null && before.$1 == all) return before.$2;
  final found =
      [r.notes, r.description, r.title].map(readRecipe).nonNulls.firstOrNull;
  _read[r] = (all, found);
  return found;
}

final _ingredients = RegExp(
    r'^\W*(?:the\s+)?(?:ingredients?|you(?:.ll| will)? need|what you need)\b[^\n:]{0,30}:?\s*(.*)$',
    caseSensitive: false);
final _method = RegExp(
    r'^\W*(?:method|steps?|instructions?|directions?|preparation|procedure|how to (?:make|cook)[^\n:]{0,40}|recipe)\s*(?::\s*(.*)|\W*)$',
    caseSensitive: false);
final _number = RegExp(
    r'^\W*(?:step\s*)?\d{1,2}(?:\uFE0F?\u20E3|\s*[.):\-\u2013](?!\d))\s*',
    caseSensitive: false);
final _bullet =
    RegExp(r'^[^\p{L}\p{N}\u00bc-\u00be\u2150-\u215e]+', unicode: true);
final _cooking = RegExp(
    r'\b(ingredients?|tbsp|tsp|tablespoons?|teaspoons?|cups?|grams?|saute|saut\u00e9|boil|fry|bake|simmer|marinate|preheat|stir|chop|knead|whisk)\b',
    caseSensitive: false);
final _notAStep = RegExp(
    r'^\W*([#@]|follow\b|save this|save for|share\b|tag\b|like\b|comment\b|dm\b|link in|by .+ on instagram|enjoy\W*$)',
    caseSensitive: false);

/// Reads ingredients and steps out of a caption. Needs at least two steps.
// ponytail: fixed rules, like the lists of places; free and instant.
Recipe? readRecipe(String text) {
  if (_cooking.allMatches(text).length < 2) return null;
  final lines = text
      // Some sites join the whole caption into one line.
      .replaceAllMapped(
          RegExp(
              r'[ \t]+(?=\d{1,2}(?:\uFE0F?\u20E3|[.)]\s)|(?:Ingredients?|Method|Steps|Instructions|Directions|Preparation)\s*:)'),
          (_) => '\n')
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s*#\S+'), '').trim())
      .where((l) => l.isNotEmpty && !_notAStep.hasMatch(l));

  final ingredients = <String>[];
  final headed = <String>[];
  final numbered = <String>[];
  var part = 0; // 1 in the ingredients, 2 in the method
  void ingredient(String line) =>
      ingredients.addAll((line.split(',').length > 2 ? line.split(',') : [line])
          .map((s) => s.replaceFirst(_bullet, '').trim())
          .where((s) => s.isNotEmpty && s.length < 90));
  for (final line in lines) {
    if (_ingredients.firstMatch(line) case final m?) {
      part = 1;
      if (m.group(1)!.isNotEmpty) ingredient(m.group(1)!);
      continue;
    }
    if (_method.firstMatch(line) case final m?) {
      part = 2;
      if ((m.group(1) ?? '').isNotEmpty) headed.add(m.group(1)!);
      continue;
    }
    final isNumbered = _number.hasMatch(line);
    final step = line
        .replaceFirst(isNumbered ? _number : _bullet, '')
        .replaceFirst(RegExp(r'["\u201d]$'), '')
        .trim();
    if (step.length < 3) continue;
    if (part == 1 && !isNumbered) {
      ingredient(line);
    } else {
      if (isNumbered) numbered.add(step);
      if (part == 2) headed.add(step);
    }
  }
  final steps = numbered.length > 1 ? numbered : headed;
  if (steps.length < 2) return null;
  return Recipe(
    ingredients.take(40).toList(),
    [for (final s in steps.take(30)) RecipeStep(s, timerIn(s))],
  );
}

/// "Simmer for 10-12 minutes" gives 10 minutes: better to look too early.
Duration? timerIn(String step) {
  final m = RegExp(
    r'(\d{1,3})(?:\s*(?:-|\u2013|to)\s*\d{1,3})?\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)\b',
    caseSensitive: false,
  ).firstMatch(step);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  final time = switch (m.group(2)![0].toLowerCase()) {
    'h' => Duration(hours: n),
    'm' => Duration(minutes: n),
    _ => Duration(seconds: n),
  };
  return time.inSeconds == 0 || time.inHours > 24 ? null : time;
}
