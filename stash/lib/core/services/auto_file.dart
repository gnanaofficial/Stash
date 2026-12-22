import '../models/collection.dart';
import '../models/resource.dart';
import 'place_finder.dart';

/// Where items go when nothing matches. Created the first time it is needed.
const unsortedId = 'col_unsorted';

/// Collections that hold everything from one kind of site.
const siteCollectionIds = {'col_youtube', 'col_reels'};

class FileSuggestion {
  /// Null when no collection fits well enough to choose for the user.
  final String? collectionId;

  /// Collections for the kind of site, on top of the topic.
  final List<String> siteIds;
  final List<String> tags;
  const FileSuggestion(this.collectionId, this.tags, {this.siteIds = const []});

  /// The topic comes first, so it is the item's main collection.
  List<String> get all => [if (collectionId != null) collectionId!, ...siteIds];

  /// The item is about somewhere you could go.
  bool get aboutPlaces =>
      tags.any(const {'food', 'travel', 'shopping'}.contains);
}

const _topics = <String, Set<String>>{
  'code': {
    'code', 'coding', 'dev', 'developer', 'programming', 'github', 'git', //
    'gitlab', 'repo', 'repository', 'api', 'sdk', 'flutter', 'python',
    'javascript', 'typescript', 'react', 'backend', 'frontend', 'framework',
    'software', 'opensource', 'npm', 'database',
  },
  'food': {
    'food', 'recipe', 'recipes', 'cafe', 'restaurant', 'eat', 'cooking', //
    'cook', 'biryani', 'dosa', 'idli', 'coffee', 'breakfast', 'lunch',
    'dinner', 'dessert', 'bakery', 'pizza', 'burger', 'foodie', 'kitchen',
    'baking', 'pasta', 'chai',
  },
  'design': {
    'design', 'designer', 'designs', 'ui', 'ux', 'figma', 'typography', //
    'inspiration', 'mobbin', 'dribbble', 'behance', 'logo', 'branding',
    'illustration', 'css', 'interface', 'interfaces', 'icons', 'fonts',
  },
  'learning': {
    'learn', 'learning', 'tutorial', 'tutorials', 'course', 'guide', //
    'guides', 'lecture', 'lesson', 'explained', 'beginner', 'beginners',
    'study', 'knowledge', 'howto', 'book', 'books', 'exam',
  },
  'travel': {
    'travel', 'trip', 'trips', 'hotel', 'hotels', 'flight', 'itinerary', //
    'beach', 'trek', 'trekking', 'vacation', 'tourism', 'resort', 'places',
  },
  'fitness': {
    'fitness', 'workout', 'workouts', 'gym', 'exercise', 'yoga', 'protein', //
    'running', 'cardio', 'muscle',
  },
  'music': {
    'music', 'song', 'songs', 'album', 'playlist', 'lyrics', 'guitar', //
    'piano', 'concert', 'singer', 'spotify',
  },
  'shopping': {
    'shopping', 'shop', 'buy', 'deal', 'deals', 'price', 'sale', 'amazon', //
    'flipkart', 'myntra', 'outfit', 'fashion',
  },
  'money': {
    'money', 'finance', 'investing', 'stocks', 'budget', 'savings', 'tax', //
    'mutual', 'funds',
  },
};

Set<String> _words(String text) => text
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((w) => w.length > 1)
    .toSet();

/// Picks the best collection and a few tags from words in the item.
/// Naming a collection counts most, then its tags, then its general topic.
FileSuggestion autoFile({
  required String url,
  required List<CollectionModel> collections,
  String title = '',
  String description = '',
  String note = '',
  ResourceType? type,
}) {
  final source = ResourceModel.detectSource(url);
  final detected = ResourceModel.detectType(url);
  final kind = type == null || type == ResourceType.link ? detected : type;
  final headline = {
    ..._words('$title $note'),
    if (mapsPlace(url) != null) ...['travel', 'places', 'spots'],
  };
  final words = {
    ...headline,
    ..._words(description),
    ..._words(Uri.tryParse(url)?.path ?? ''),
    if (source == 'github') ...['github', 'repo', 'code'],
  };

  // A topic needs one strong word (title or note) or two weaker ones.
  int topicScore(Set<String> topic) =>
      topic.intersection(words).length + topic.intersection(headline).length;
  final topics = [
    for (final MapEntry(key: name, value: vocabulary) in _topics.entries)
      if (topicScore(vocabulary) >= 2) (name, topicScore(vocabulary)),
  ]..sort((a, b) => b.$2.compareTo(a.$2));

  String? best;
  var bestScore = 1;
  for (final c in collections) {
    if (c.id == unsortedId || siteCollectionIds.contains(c.id)) continue;
    final name = _words(c.name).where((w) => w.length > 2).toSet();
    final about = {...name, for (final t in c.tags) ..._words(t)};
    var score = name.intersection(headline).length * 3 +
        about.intersection(words).length;
    for (final (topic, points) in topics) {
      if (_topics[topic]!.intersection(about).isNotEmpty) score += points;
    }
    if (score > bestScore) {
      best = c.id;
      bestScore = score;
    }
  }

  final hashtags = RegExp(r'#([\p{L}\p{N}_]{3,24})', unicode: true)
      .allMatches('$title $note $description')
      .map((m) => m.group(1)!.toLowerCase());
  final tags = <String>{
    if (source == 'github') 'repo',
    if (kind == ResourceType.reel) 'reel',
    if (kind == ResourceType.video) 'video',
    if (kind == ResourceType.document) 'pdf',
    ...topics.take(2).map((t) => t.$1),
    ...hashtags,
  };
  return FileSuggestion(best, tags.take(4).toList(), siteIds: [
    if (source == 'youtube') 'col_youtube',
    if (kind == ResourceType.reel) 'col_reels',
  ]);
}
