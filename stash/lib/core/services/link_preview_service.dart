import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import '../models/resource.dart';
import 'link_parser.dart';
import 'page_reader.dart';
import 'place_finder.dart';

class LinkPreviewData {
  final String title;
  final String description;
  final String thumbnailUrl;
  final String source;
  final ResourceType type;

  const LinkPreviewData({
    required this.title,
    required this.description,
    required this.thumbnailUrl,
    required this.source,
    required this.type,
  });
}

enum LinkStatus {
  /// The page answered and described itself.
  ok,

  /// Gone, or the site does not exist.
  broken,

  /// The site answered but hides whether the page is real (login walls, bot
  /// checks, server errors).
  unconfirmed,

  /// No internet, or no answer in time. Worth trying again later.
  offline,
}

class LinkCheck {
  final LinkStatus status;

  /// The link to save. Short links are replaced by where they lead.
  final String url;
  final LinkPreviewData preview;

  /// Why a link is broken, ready to show.
  final String reason;

  const LinkCheck(this.status, this.url, this.preview, [this.reason = '']);
}

class LinkPreviewService {
  static final LinkPreviewService _instance =
      LinkPreviewService.withClient(browser: readPage);
  factory LinkPreviewService() => _instance;

  LinkPreviewService.withClient(
      {http.Client? client,
      Future<bool> Function()? isOnline,
      PageReader? browser})
      : _browser = browser,
        _client = client ?? http.Client(),
        _isOnline = isOnline ?? _lookup;

  final http.Client _client;
  final PageReader? _browser;
  final Future<bool> Function() _isOnline;

  static const _timeout = Duration(seconds: 8);
  static const _maxBytes = 1500000;
  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    'Accept-Language': 'en',
  };
  static const _shorteners = {
    'bit.ly',
    't.co',
    'tinyurl.com',
    'goo.gl',
    'maps.app.goo.gl',
    'lnkd.in',
    'cutt.ly',
    'rb.gy',
  };

  /// Page titles that only say "you are not logged in" or "you look like a bot".
  static final _wallTitle = RegExp(
    r'^(instagram|login.*instagram|x|log in.*|sign in.*|just a moment.*|access denied|robot check|attention required.*|are you a (robot|human).*|reddit - .*|facebook)$',
    caseSensitive: false,
  );

  static Future<bool> _lookup() async {
    try {
      final hosts =
          await InternetAddress.lookup('example.com').timeout(_timeout);
      return hosts.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<LinkPreviewData> fetchPreview(String url) async =>
      (await check(url)).preview;

  Future<LinkCheck> check(String url, {bool retry = true}) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.host.isEmpty ||
        !uri.isScheme('http') && !uri.isScheme('https')) {
      return LinkCheck(
          LinkStatus.broken, url, _fallback(url), 'That is not a web link.');
    }
    try {
      final videoId = youtubeId(uri);
      if (videoId != null) {
        final result = await _checkYoutube(url, videoId);
        if (result != null) return result;
      }
      return await _checkPage(url, uri);
    } on SocketException {
      return _unreachable(url, retry);
    } on http.ClientException {
      return _unreachable(url, retry);
    } on TimeoutException {
      return LinkCheck(LinkStatus.offline, url, _fallback(url));
    } catch (_) {
      return LinkCheck(LinkStatus.unconfirmed, url, _fallback(url));
    }
  }

  Future<LinkCheck> _unreachable(String url, bool retry) async {
    if (!await _isOnline()) {
      return LinkCheck(LinkStatus.offline, url, _fallback(url));
    }
    // A connection that is just coming back fails some lookups at first.
    if (retry) {
      await Future<void>.delayed(const Duration(seconds: 1));
      return check(url, retry: false);
    }
    return LinkCheck(LinkStatus.broken, url, _fallback(url),
        '${Uri.parse(url).host} could not be reached. Check the spelling.');
  }

  /// YouTube serves a normal page even for deleted videos; oEmbed does not.
  /// Null means oEmbed could not tell, so the page is used instead.
  Future<LinkCheck?> _checkYoutube(String url, String id) async {
    final response = await _client
        .get(Uri.https('www.youtube.com', '/oembed', {
          'format': 'json',
          'url': 'https://www.youtube.com/watch?v=$id',
        }))
        .timeout(_timeout);
    if (response.statusCode == 400 || response.statusCode == 404) {
      return LinkCheck(LinkStatus.broken, url, _fallback(url),
          'YouTube has no video at that link. It may be deleted.');
    }
    if (response.statusCode != 200) return null;
    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final channel = json['author_name'] as String? ?? '';
    return LinkCheck(
      LinkStatus.ok,
      url,
      LinkPreviewData(
        title: json['title'] as String? ?? 'YouTube video',
        description: channel.isEmpty ? '' : 'By $channel',
        thumbnailUrl: json['thumbnail_url'] as String? ?? '',
        source: 'youtube',
        type: ResourceModel.detectType(url),
      ),
    );
  }

  Future<LinkCheck> _checkPage(String url, Uri uri) async {
    final request = http.Request('GET', uri)..headers.addAll(_headers);
    final response = await _client.send(request).timeout(_timeout);
    final code = response.statusCode;

    if (code == 404 || code == 410) {
      unawaited(response.stream.listen((_) {}).cancel());
      return LinkCheck(LinkStatus.broken, url, _fallback(url),
          'That page does not open ($code). It may be deleted or private.');
    }
    if (code != 200) {
      unawaited(response.stream.listen((_) {}).cancel());
      return LinkCheck(LinkStatus.unconfirmed, url, _fallback(url));
    }

    var finalUri = uri;
    if (response case http.BaseResponseWithUrl(url: final landed)) {
      finalUri = landed;
    }
    final saveUrl =
        _shorteners.contains(uri.host) ? normalizeUrl('$finalUri') : url;

    final contentType = response.headers['content-type'] ?? '';
    if (contentType.isNotEmpty && !contentType.contains('html')) {
      unawaited(response.stream.listen((_) {}).cancel());
      final isPdf = contentType.contains('pdf');
      final name = finalUri.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
      return LinkCheck(
        LinkStatus.ok,
        saveUrl,
        LinkPreviewData(
          title: name ?? finalUri.host,
          description: '',
          thumbnailUrl: contentType.startsWith('image/') ? '$finalUri' : '',
          source: isPdf ? 'pdf' : ResourceModel.detectSource(saveUrl),
          type:
              isPdf ? ResourceType.document : ResourceModel.detectType(saveUrl),
        ),
      );
    }

    final document = html_parser.parse(
        utf8.decode(await _readSome(response.stream), allowMalformed: true));
    String meta(List<String> names) {
      for (final name in names) {
        final content = (document.querySelector('meta[property="$name"]') ??
                document.querySelector('meta[name="$name"]'))
            ?.attributes['content']
            ?.trim();
        if (content != null && content.isNotEmpty) return content;
      }
      return '';
    }

    var title = meta(['og:title', 'twitter:title']);
    if (title.isEmpty) {
      title = document.querySelector('title')?.text.trim() ?? '';
    }
    title = title.replaceAll(RegExp(r'\s+'), ' ');
    final maps = mapsPlace('$finalUri');
    if (maps != null && maps.name.isNotEmpty) title = maps.name;
    if (title.isEmpty || _wallTitle.hasMatch(title)) {
      return _askBrowser(saveUrl);
    }

    final image = meta(['og:image', 'twitter:image']);
    return LinkCheck(
      LinkStatus.ok,
      saveUrl,
      LinkPreviewData(
        title: title,
        description: meta(['og:description', 'description']),
        thumbnailUrl: image.isEmpty ? '' : '${finalUri.resolve(image)}',
        source: ResourceModel.detectSource(saveUrl),
        type: ResourceModel.detectType(saveUrl),
      ),
    );
  }

  /// Some sites only describe a page to a real browser, so open it in one.
  Future<LinkCheck> _askBrowser(String url) async {
    final info = await _browser?.call(url).catchError((_) => null);
    if (info != null && info.notFound) {
      return LinkCheck(LinkStatus.broken, url, _fallback(url),
          'That page is not available. It may be deleted or private.');
    }
    if (info == null || _wallTitle.hasMatch(info.title)) {
      return LinkCheck(LinkStatus.unconfirmed, url, _fallback(url));
    }
    return LinkCheck(LinkStatus.ok, url, previewFromPage(url, info));
  }

  /// The tags we need sit in the page head, so very large pages are cut off.
  Future<List<int>> _readSome(Stream<List<int>> stream) async {
    final bytes = <int>[];
    await for (final chunk in stream.timeout(_timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > _maxBytes) break;
    }
    return bytes;
  }

  LinkPreviewData _fallback(String url) {
    final source = ResourceModel.detectSource(url);
    final type = ResourceModel.detectType(url);
    final host = (Uri.tryParse(url)?.host ?? url).replaceFirst('www.', '');
    final title = switch ((source, type)) {
      ('instagram', ResourceType.reel) => 'Instagram reel',
      ('instagram', _) => 'Instagram link',
      ('youtube', _) => 'YouTube video',
      ('x', _) => 'Post on X',
      _ => host.isEmpty ? url : host,
    };
    return LinkPreviewData(
      title: title,
      description: '',
      thumbnailUrl: '',
      source: source,
      type: type,
    );
  }
}

/// Titles used when a site hides the real one.
const standInTitles = {'Instagram reel', 'Instagram link', 'Post on X'};

/// Instagram titles read `Name on Instagram: "caption"`. The caption is what
/// people remember, so it becomes the title and the name the description.
LinkPreviewData previewFromPage(String url, PageInfo info) {
  var title = info.title;
  var description = info.description;
  final post =
      RegExp(r'^(.+?) on Instagram: ["\u201c](.*)["\u201d]\s*$', dotAll: true)
          .firstMatch(info.title);
  if (post != null) {
    final caption = post.group(2)!.trim();
    final line = caption.split('\n').map((l) => l.trim()).firstWhere(
        (l) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(l),
        orElse: () => '');
    title = line.isEmpty ? '${post.group(1)} on Instagram' : line;
    description = '$caption\nBy ${post.group(1)}'.trim();
  }
  String clip(String text, int max) => text.runes.length <= max
      ? text
      : '${String.fromCharCodes(text.runes.take(max)).trimRight()}...';
  return LinkPreviewData(
    title: clip(title, 120),
    // Instagram's own limit: lists of places need the whole caption.
    description: clip(description, 2300),
    thumbnailUrl: isWebLink(info.image) ? info.image : '',
    source: ResourceModel.detectSource(url),
    type: ResourceModel.detectType(url),
  );
}
