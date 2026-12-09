import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// TikTok's official embed player (`https://www.tiktok.com/player/v1/<id>`) in a WebView.
/// It reports time and state through postMessage, which the page forwards to Flutter, so
/// subtitles can be synced like on YouTube.
class TikTokPlayer {
  final WebViewController web;
  final void Function(String type, Object? value) onEvent;

  TikTokPlayer(String id, {required this.onEvent}) : web = _controller() {
    if (!RegExp(r'^\d{5,25}$').hasMatch(id)) throw ArgumentError('bad TikTok id'); // goes into the page's HTML
    web
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('Tt', onMessageReceived: (m) {
        try {
          final d = jsonDecode(m.message);
          if (d is Map && d['type'] is String) onEvent(d['type'], d['value']);
        } catch (_) {} // not ours
      })
      // The page never leaves our player HTML: links in the player (profile, "watch on TikTok") are blocked.
      ..setNavigationDelegate(NavigationDelegate(
          onNavigationRequest: (r) => !r.isMainFrame || r.url == _base
              ? NavigationDecision.navigate
              : NavigationDecision.prevent))
      // Same origin as the player, so its cookies are first-party (third-party ones are blocked
      // and the player then fails with "Unable to load player").
      ..loadHtmlString(_html(id), baseUrl: _base);
  }

  static const _base = 'https://www.tiktok.com/';

  static WebViewController _controller() {
    final c = WebViewController();
    if (c.platform case final AndroidWebViewController a) {
      a.setMediaPlaybackRequiresUserGesture(false);
      // The player runs in an iframe (third party to our page) and won't load without its own cookies.
      AndroidWebViewCookieManager(const PlatformWebViewCookieManagerCreationParams()).setAcceptThirdPartyCookies(a, true);
    }
    return c;
  }

  Future<void> _cmd(String type, [Object? value]) =>
      web.runJavaScript('cmd(${jsonEncode(type)}, ${jsonEncode(value)})').catchError((_) {});

  Future<void> play() => _cmd('play');
  Future<void> pause() => _cmd('pause');
  Future<void> seekMs(int ms) => _cmd('seekTo', ms / 1000);
  Future<void> unMute() => _cmd('unMute');

  Widget view() => WebViewWidget(controller: web);

  // the id goes into HTML that runs as tiktok.com: TikTok ids are digits only, anything else is refused here
  static String _html(String id) => !RegExp(r'^\d{5,25}$').hasMatch(id) ? '<!DOCTYPE html><html></html>' : '''<!DOCTYPE html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
</head><body>
<iframe id="p" allow="autoplay; encrypted-media; fullscreen" onload="hideBanner(this)"
 src="https://www.tiktok.com/player/v1/$id?controls=0&progress_bar=0&play_button=0&volume_control=0&fullscreen_button=0&timestamp=0&loop=0&autoplay=1&music_info=0&description=0&rel=0&native_context_menu=0&closed_caption=0"></iframe>
<script>
window.addEventListener('message', function (e) {
  if (e.origin !== 'https://www.tiktok.com') return;
  var d = e.data;
  if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { return; } }
  if (d && d['x-tiktok-player'] && typeof d.type === 'string') Tt.postMessage(JSON.stringify({type: d.type, value: d.value}));
});
// Its cookie banner would cover the video and can't be tapped (Flutter owns the touches);
// without an answer TikTok only sets essential cookies.
function hideBanner(f) {
  try { var st = f.contentDocument.createElement('style'); st.textContent = 'tiktok-cookie-banner{display:none!important}'; f.contentDocument.head.appendChild(st); } catch (_) {}
}
function cmd(t, v) {
  document.getElementById('p').contentWindow.postMessage({type: t, value: v, 'x-tiktok-player': true}, 'https://www.tiktok.com');
}
</script></body></html>''';
}
