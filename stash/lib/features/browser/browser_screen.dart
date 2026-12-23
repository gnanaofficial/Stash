import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/link_preview_service.dart';
import '../../core/services/page_reader.dart';
import '../../core/services/prefs.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';

/// Opens a saved item inside Stash. Files go to the phone's own viewer, since
/// a web page view cannot show them.
Future<void> openResource(BuildContext context, ResourceModel item) async {
  if (!isWebLink(item.url)) return;
  if (item.type == ResourceType.document || Prefs.isOn(Prefs.openOutside)) {
    await launchUrl(Uri.parse(item.url), mode: LaunchMode.externalApplication);
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => BrowserScreen(item: item)),
  );
}

class BrowserScreen extends ConsumerStatefulWidget {
  final ResourceModel item;
  const BrowserScreen({super.key, required this.item});

  @override
  ConsumerState<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends ConsumerState<BrowserScreen> {
  late final WebViewController _page;
  int _progress = 0;
  String? _error;
  late String _host = Uri.parse(widget.item.url).host;

  @override
  void initState() {
    super.initState();
    openBrowsers++;
    _page = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        // Pages may not jump out to other apps on their own.
        onNavigationRequest: (request) => isWebLink(request.url)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onProgress: (value) => _update(() => _progress = value),
        onUrlChange: (change) => _update(() {
          final host = Uri.tryParse(change.url ?? '')?.host ?? '';
          if (host.isNotEmpty) _host = host;
        }),
        onPageStarted: (_) => _update(() => _error = null),
        onPageFinished: (_) => _refreshItem(),
        onWebResourceError: (error) {
          if (error.isForMainFrame ?? true) {
            _update(() => _error = 'This page did not load.');
          }
        },
      ))
      ..loadRequest(Uri.parse(widget.item.url));
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  /// Sites like Instagram use picture links that expire, and older items may
  /// have no details at all. Opening the item brings both up to date.
  Future<void> _refreshItem() async {
    final url = await _page.currentUrl();
    if (!mounted || url == null) return;
    if (Uri.parse(url).host != Uri.parse(widget.item.url).host) return;
    final info = await readInfo(_page);
    if (!mounted || info == null || info.notFound) return;
    final item = ref
        .read(resourcesProvider)
        .where((r) => r.id == widget.item.id)
        .firstOrNull;
    if (item == null || item.source != 'instagram') return;
    final preview = previewFromPage(item.url, info);
    final needsTitle = standInTitles.contains(item.title);
    if (!needsTitle && item.thumbnailUrl == preview.thumbnailUrl) return;
    if (needsTitle) {
      item
        ..title = preview.title
        ..description = preview.description;
    }
    if (preview.thumbnailUrl.isNotEmpty) {
      item.thumbnailUrl = preview.thumbnailUrl;
    }
    await ref.read(resourcesProvider.notifier).addResource(item);
  }

  @override
  void dispose() {
    openBrowsers--;
    _page.loadRequest(Uri.parse('about:blank'));
    forgetLogins();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _page.canGoBack()) {
          await _page.goBack();
        } else {
          navigator.pop();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    RoundIconButton(
                      icon: CupertinoIcons.xmark,
                      label: 'Close',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          _host.replaceFirst('www.', ''),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong,
                        ),
                      ),
                    ),
                    RoundIconButton(
                      icon: CupertinoIcons.arrow_up_right,
                      label: 'Open in its app or browser',
                      onTap: () => launchUrl(Uri.parse(widget.item.url),
                          mode: LaunchMode.externalApplication),
                    ),
                    const SizedBox(width: 8),
                    RoundIconButton(
                      icon: CupertinoIcons.ellipsis,
                      label: 'More actions',
                      onTap: () => showItemActions(context, widget.item,
                          inBrowser: true),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 3,
                child: _progress < 100
                    ? LinearProgressIndicator(
                        value: _progress / 100,
                        color: AppColors.ink,
                        backgroundColor: AppColors.sunken,
                      )
                    : null,
              ),
              Expanded(
                child: _error == null
                    ? WebViewWidget(controller: _page)
                    : EmptyState(
                        icon: CupertinoIcons.wifi_slash,
                        title: _error!,
                        message: 'Check your internet and try again.',
                        action: AppButton(
                          label: 'Try again',
                          height: 46,
                          onTap: () {
                            setState(() => _error = null);
                            _page.loadRequest(Uri.parse(widget.item.url));
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
