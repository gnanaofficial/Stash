import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// What a page says about itself once a real browser has opened it.
class PageInfo {
  final String title;
  final String description;
  final String image;
  final bool notFound;
  const PageInfo({
    this.title = '',
    this.description = '',
    this.image = '',
    this.notFound = false,
  });

  /// [json] is what [_script] returns. Null when the page said nothing yet.
  static PageInfo? parse(Object? json) {
    try {
      var data = json;
      // Android hands back a JSON string that itself holds JSON.
      while (data is String) {
        data = jsonDecode(data);
      }
      if (data is! Map) return null;
      final info = PageInfo(
        title: '${data['title'] ?? ''}'.trim(),
        description: '${data['description'] ?? ''}'.trim(),
        image: '${data['image'] ?? ''}'.trim(),
        notFound: RegExp(r'page not found', caseSensitive: false)
            .hasMatch('${data['page'] ?? ''}'),
      );
      return info.title.isEmpty && !info.notFound ? null : info;
    } catch (_) {
      return null;
    }
  }
}

typedef PageReader = Future<PageInfo?> Function(String url);

const _script = '''
(function () {
  var pick = function (names) {
    for (var i = 0; i < names.length; i++) {
      var tag = document.querySelector('meta[property="' + names[i] + '"],meta[name="' + names[i] + '"]');
      if (tag && tag.content) return tag.content;
    }
    return '';
  };
  return JSON.stringify({
    page: document.title,
    title: pick(['og:title', 'twitter:title']),
    description: pick(['og:description', 'description']),
    image: pick(['og:image', 'twitter:image'])
  });
})()''';

bool isWebLink(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      (uri.isScheme('https') || uri.isScheme('http')) &&
      uri.host.isNotEmpty;
}

/// Screens that currently show a page. Their logins are left alone.
int openBrowsers = 0;

/// Stash never keeps anyone logged in to a site: pages are always read, and
/// the next visit always starts, as a signed-out visitor.
Future<void> forgetLogins() async {
  if (openBrowsers == 0) await WebViewCookieManager().clearCookies();
}

Future<PageInfo?> readInfo(WebViewController controller) async {
  try {
    return PageInfo.parse(
        await controller.runJavaScriptReturningResult(_script));
  } catch (_) {
    return null;
  }
}

/// Opens [url] in a browser that is not shown and reads its preview, for sites
/// that only describe a page to real browsers. Null when it says nothing.
Future<PageInfo?> readPage(String url) async {
  if (!isWebLink(url)) return null;
  await forgetLogins();
  final controller = WebViewController();
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.setBackgroundColor(Colors.white);
  await controller.setNavigationDelegate(NavigationDelegate(
    onNavigationRequest: (request) => isWebLink(request.url)
        ? NavigationDecision.navigate
        : NavigationDecision.prevent,
  ));
  try {
    await controller.loadRequest(Uri.parse(url));
    for (var i = 0; i < 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final info = await readInfo(controller);
      if (info != null) return info;
    }
    return null;
  } finally {
    // Stops scripts and video that would otherwise keep running unseen.
    unawaited(controller.loadRequest(Uri.parse('about:blank')));
  }
}
