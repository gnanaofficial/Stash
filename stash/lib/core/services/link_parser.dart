/// Finding, cleaning and comparing links. Pure functions, no network.
library;

final _link = RegExp(
  r'https?://[^\s<>"]+'
  r'|(?<![@\w./-])www\.[^\s<>"]+'
  r'|(?<![@\w./-])(?:[a-z0-9-]+\.)+(?:com|org|net|io|dev|in|co|ai|app|be|me|gg|gl|ly|edu|gov|tv|xyz|uk)(?:/[^\s<>"]*)?(?![\w@-])',
  caseSensitive: false,
);

final _tracking = RegExp(
  r'^(utm_.*|igsh|igshid|fbclid|gclid|si|feature|ref_src|mc_cid|mc_eid)$',
);

/// Every link in [text], cleaned and without repeats.
List<String> extractUrls(String text) {
  final seen = <String>{};
  return [
    for (final match in _link.allMatches(text))
      if (normalizeUrl(match.group(0)!) case final url
          when seen.add(linkKey(url)))
        url,
  ];
}

/// What is left of [text] once links are removed, used as a note.
String textWithoutUrls(String text) =>
    text.replaceAll(_link, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Adds a missing scheme, and drops trailing punctuation and tracking tags.
String normalizeUrl(String raw) {
  var url = raw.trim().replaceFirst(RegExp(r'''[.,;:!?'"*\]}]+$'''), '');
  if (url.endsWith(')') && !url.contains('(')) {
    url = url.replaceFirst(RegExp(r'\)+[.,;:!?]*$'), '');
  }
  if (!url.toLowerCase().startsWith('http')) url = 'https://$url';
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty || !uri.hasQuery) return url;

  final kept = uri.query
      .split('&')
      .where((p) => p.isNotEmpty && !_tracking.hasMatch(p.split('=').first))
      .join('&');
  if (kept == uri.query) return url;
  final start = url.indexOf('?');
  final hash = url.indexOf('#', start);
  return url.substring(0, start) +
      (kept.isEmpty ? '' : '?$kept') +
      (hash < 0 ? '' : url.substring(hash));
}

/// Two links with the same key are the same page.
String linkKey(String url) {
  final uri = Uri.tryParse(normalizeUrl(url));
  if (uri == null) return url;
  final video = youtubeId(uri);
  if (video != null) return 'youtube:$video';
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
  final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  final query = (uri.query.split('&')..sort()).join('&');
  return '$host$path?$query#${uri.fragment}';
}

/// The video id in any kind of YouTube link, or null.
String? youtubeId(Uri uri) {
  final host =
      uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|music)\.'), '');
  final parts = uri.pathSegments;
  String? id;
  if (host == 'youtu.be') {
    id = parts.firstOrNull;
  } else if (host == 'youtube.com') {
    id = switch (parts.firstOrNull) {
      'watch' => uri.queryParameters['v'],
      'shorts' || 'live' || 'embed' => parts.elementAtOrNull(1),
      _ => null,
    };
  }
  return id == null || id.isEmpty ? null : id;
}
