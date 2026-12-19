import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

Future<void> openInstagram(BuildContext context, String url) async {
  try {
    if (await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } catch (_) {
    // Report below; the current screen stays usable.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Instagram açılamadı. Tekrar deneyin.')),
  );
}

/// Instagram's own embed for a public post: cover, play button and account.
class InstagramPreview extends StatefulWidget {
  const InstagramPreview({super.key, required this.url});

  /// Canonical address from normalizeInstagramVideoUrl.
  final String url;

  /// Account bar plus the 4:5 media area. Likes and comments below it are cut.
  static double heightFor(double width) => 54 + width * 1.25;

  @override
  State<InstagramPreview> createState() => _InstagramPreviewState();
}

class _InstagramPreviewState extends State<InstagramPreview> {
  static const _page = 'https://www.demirturkinsaat.com/';
  WebViewController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(InstagramPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  Future<void> _load() async {
    _failed = false;
    // Platforms without a web view (desktop, web) show the link card instead.
    final platform = WebViewPlatform.instance;
    if (platform == null) return;
    final controller = _controller ??= WebViewController.fromPlatformCreationParams(
      platform is WebKitWebViewPlatform
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
            )
          : const PlatformWebViewControllerCreationParams(),
    );
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(Colors.black);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigation,
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fail();
          },
        ),
      );
      if (!mounted) return;
      // The embed has no mobile viewport of its own, so it needs this frame.
      await controller.loadHtmlString('''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<style>html,body{margin:0;height:100%;overflow:hidden;background:#000}
iframe{display:block;border:0;width:100%;height:calc(100% + 200px)}</style></head>
<body><iframe src="${widget.url}embed/" scrolling="no" allowfullscreen
allow="encrypted-media; fullscreen; picture-in-picture"></iframe></body></html>
''', baseUrl: _page);
    } catch (_) {
      _fail();
    }
  }

  void _fail() {
    if (mounted) setState(() => _failed = true);
  }

  NavigationDecision _onNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.scheme == 'about' || request.url == _page) {
      return NavigationDecision.navigate;
    }
    final isInstagram =
        uri.scheme == 'https' &&
        (uri.host == 'instagram.com' || uri.host.endsWith('.instagram.com'));
    if (!request.isMainFrame) return NavigationDecision.navigate;
    // Profile and post links leave the preview and open Instagram itself.
    if (isInstagram && mounted) {
      unawaited(openInstagram(context, request.url));
    }
    return NavigationDecision.prevent;
  }

  @override
  void dispose() {
    // Stops a playing video; the platform view can outlive this widget.
    unawaited(
      _controller
          ?.loadRequest(Uri.parse('about:blank'))
          .catchError((Object _) {}),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null && !_failed) {
      return WebViewWidget(controller: controller);
    }
    return Semantics(
      button: true,
      label: 'Videoyu Instagram’da aç',
      child: GestureDetector(
        onTap: () => openInstagram(context, widget.url),
        child: const ColoredBox(
          color: Color(0xFF292522),
          child: Center(
            child: Icon(
              Icons.play_circle_outline,
              size: 58,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
