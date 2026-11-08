import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// The official YouTube trailer, played inside the detail page rather than as
/// a separate route: a rounded black card with a title bar, a 16:9 embed and a
/// close button. It never touches orientation or system UI, so the host page
/// stays exactly as it was; YouTube's own fullscreen button still works.
///
/// Give it a new key for each play so a replay starts from a fresh WebView.
class InlineTrailerPlayer extends StatefulWidget {
  const InlineTrailerPlayer({
    super.key,
    required this.youtubeId,
    required this.title,
    required this.onClose,
  });

  /// YouTube video id, as Jikan returns it in `trailer.youtube_id`.
  final String youtubeId;

  /// Shown in the title bar.
  final String title;

  /// Called by the close button. The host removes this widget, which tears
  /// down the WebView and stops playback.
  final VoidCallback onClose;

  @override
  State<InlineTrailerPlayer> createState() => _InlineTrailerPlayerState();
}

class _InlineTrailerPlayerState extends State<InlineTrailerPlayer> {
  /// YouTube asks embedding apps to identify themselves with a referrer built
  /// from the bundle id; without one, embeds fail with "error 153". Loading
  /// the wrapper page from this origin makes the iframe send it.
  static const String _origin = 'https://com.rosoume.kioku';

  static final RegExp _validId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

  WebViewController? _controller;
  bool _loading = true;
  bool _failed = false;

  Uri get _watchUrl =>
      Uri.parse('https://www.youtube.com/watch?v=${widget.youtubeId}');

  @override
  void initState() {
    super.initState();
    // webview_flutter has no web implementation; the web build gets the
    // "open on YouTube" fallback instead. The id is interpolated into HTML, so
    // anything that is not a plain YouTube id is rejected outright.
    if (kIsWeb || !_validId.hasMatch(widget.youtubeId)) {
      _loading = false;
      _failed = true;
      return;
    }
    _load();
  }

  @override
  void dispose() {
    _controller = null;
    super.dispose();
  }

  void _load() {
    final controller = _createController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..enableZoom(false)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigationRequest,
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            setState(() {
              _loading = false;
              _failed = true;
            });
          },
        ),
      )
      ..loadHtmlString(_embedHtml(widget.youtubeId), baseUrl: _origin);
    _controller = controller;
  }

  /// Autoplay is allowed because the player only ever opens from the viewer's
  /// tap on "Watch trailer". Inline playback keeps the video in the card on
  /// iOS instead of jumping straight to the native fullscreen player.
  WebViewController _createController() {
    final PlatformWebViewControllerCreationParams params =
        defaultTargetPlatform == TargetPlatform.iOS
            ? WebKitWebViewControllerCreationParams(
                allowsInlineMediaPlayback: true,
                mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
              )
            : const PlatformWebViewControllerCreationParams();
    final controller = WebViewController.fromPlatformCreationParams(params);
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    return controller;
  }

  /// The iframe navigates freely inside itself. A top-level navigation means
  /// the viewer tapped through to YouTube (the logo, "watch on YouTube", an
  /// end-screen video), so hand that to the YouTube app or browser instead of
  /// replacing the trailer.
  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    if (!request.isMainFrame || request.url.startsWith(_origin)) {
      return NavigationDecision.navigate;
    }
    final uri = Uri.tryParse(request.url);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return NavigationDecision.prevent;
  }

  void _retry() {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _load();
  }

  static String _embedHtml(String id) => '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
  iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; }
</style>
</head>
<body>
<iframe
  src="https://www.youtube.com/embed/$id?autoplay=1&playsinline=1&rel=0&modestbranding=1"
  allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
  referrerpolicy="strict-origin-when-cross-origin"
  allowfullscreen></iframe>
</body>
</html>
''';

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        color: Colors.black,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTitleBar(),
            AspectRatio(aspectRatio: 16 / 9, child: _buildVideoArea()),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              gradient: AppColors.brand,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(15, color: Colors.white),
            ),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).t('open_youtube'),
            icon: const Icon(Icons.open_in_new_rounded,
                color: Colors.white70, size: 20),
            onPressed: () =>
                launchUrl(_watchUrl, mode: LaunchMode.externalApplication),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildVideoArea() {
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (controller != null && !_failed)
          WebViewWidget(controller: controller),
        if (_loading)
          const ColoredBox(
            color: Colors.black,
            child: Center(
              child: CircularProgressIndicator(
                color: AppColors.primaryBright,
                strokeWidth: 3,
              ),
            ),
          ),
        if (_failed) _buildError(),
      ],
    );
  }

  Widget _buildError() {
    final l = AppLocalizations.of(context);
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.smart_display_rounded,
                  color: Colors.white54, size: 36),
              const SizedBox(height: 10),
              Text(
                l.t('trailer_error'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (!kIsWeb && _validId.hasMatch(widget.youtubeId))
                    TextButton(onPressed: _retry, child: Text(l.t('retry'))),
                  TextButton(
                    onPressed: () => launchUrl(_watchUrl,
                        mode: LaunchMode.externalApplication),
                    child: Text(l.t('open_youtube')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
