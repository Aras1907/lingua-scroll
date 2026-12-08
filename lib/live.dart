import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'data.dart';
import 'word_sheet.dart';

/// Portuguese TV/radio channels that stream on YouTube (official channels). Some are live 24/7
/// (Euronews, Fátima), others only during news or events; the list shows who is live right now.
const liveChannels = [
  ('UCUmEPYxmnyQDeRUcFkslmQw', 'Euronews em Português', 'News, 24/7'),
  ('UCbiirstEB3KnKhm7i91dKYg', 'CNN Portugal', 'News'),
  ('UCIM-wfyv9hg2oEiA81mQc2A', 'RTP Notícias', 'News'),
  ('UCWPpeeDOykyH5ducPITCDPw', 'RTP', 'TV'),
  ('UC4fG5nWciEoORzJ9M-piWxA', 'RTP Play', 'TV'),
  ('UCpiCOeyRdCLh8vKXYQZjOeA', 'CMTV', 'News'),
  ('UCd9Xxvg1Y-pUiYRkgxwFf5g', 'Porto Canal', 'Regional TV'),
  ('UCbvWR9zvVzTatTE2BT4xNMw', 'Canal 11', 'Football'),
  ('UCAFtSyiazoL-f6ufljgJzzA', 'Rádio Comercial', 'Radio'),
  ('UCOAjX8pc2fY1S5AqsXvZywg', 'Santuário de Fátima', 'Religious, 24/7'),
  ('UCm0_NzofPCXJ44djiyz_uBg', 'Novo Tempo Portugal', 'Religious, 24/7'),
];

/// The video id a channel is streaming right now (its /live page points at the stream), or null.
Future<String?> liveVideoId(String channelId) async {
  const dbg = String.fromEnvironment('LIVE_DEBUG');
  if (dbg.isNotEmpty) return dbg;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.https('www.youtube.com', '/channel/$channelId/live'));
    req.headers
      ..set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36')
      ..set(HttpHeaders.acceptLanguageHeader, 'pt-PT,pt;q=0.9')
      ..set(HttpHeaders.cookieHeader, 'SOCS=CAI'); // skip the EU consent page
    final html = await (await req.close().timeout(const Duration(seconds: 12))).transform(utf8.decoder).join();
    final canon = RegExp(r'<link rel="canonical" href="https://www\.youtube\.com/watch\?v=([A-Za-z0-9_-]{11})"').firstMatch(html);
    // the canonical link points at the stream only while it's live (otherwise at the channel)
    return canon != null && html.contains('"isLive":true') ? canon.group(1) : null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<void> openLive(BuildContext context, Store store) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => LiveListPage(store: store)));

class LiveListPage extends StatefulWidget {
  final Store store;
  const LiveListPage({super.key, required this.store});
  @override
  State<LiveListPage> createState() => _LiveListPageState();
}

class _LiveListPageState extends State<LiveListPage> {
  final Map<String, String?> _live = {}; // channel -> video id (null = offline); missing = checking

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(_live.clear);
    await Future.wait([
      for (final (id, _, _) in liveChannels)
        liveVideoId(id).then((v) {
          if (mounted) setState(() => _live[id] = v);
        }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sorted = [...liveChannels]..sort((a, b) => (_live[a.$1] == null ? 1 : 0).compareTo(_live[b.$1] == null ? 1 : 0));
    return Scaffold(
      appBar: AppBar(title: const Text('Live TV')),
      body: RefreshIndicator(
        onRefresh: _check,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text("Portuguese channels streaming on YouTube. The live transcript comes from YouTube's live captions "
                '(speech recognition: may contain mistakes), and every word is tappable.', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          for (final (id, name, kind) in sorted)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: _live[id] != null ? Colors.red : cs.surfaceContainerHighest,
                child: Icon(Icons.live_tv, color: _live[id] != null ? Colors.white : cs.onSurfaceVariant),
              ),
              title: Text(name),
              subtitle: Text(!_live.containsKey(id) ? '$kind · checking…' : (_live[id] != null ? '$kind · LIVE now' : '$kind · not live now')),
              enabled: _live[id] != null,
              onTap: _live[id] == null
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveWatchPage(store: widget.store, videoId: _live[id]!, title: name))),
            ),
        ]),
      ),
    );
  }
}

/// Live stream + rolling transcript. YouTube's player shows live speech-recognition captions; the page and the
/// player iframe share the youtube.com origin, so the caption text can be read from the iframe and redrawn
/// here as tappable words (YouTube's own caption box is hidden).
class LiveWatchPage extends StatefulWidget {
  final Store store;
  final String videoId, title;
  const LiveWatchPage({super.key, required this.store, required this.videoId, required this.title});
  @override
  State<LiveWatchPage> createState() => _LiveWatchPageState();
}

class _LiveWatchPageState extends State<LiveWatchPage> {
  late final YoutubePlayerController player;
  final List<String> lines = [];
  final _scroll = ScrollController();
  Timer? _poll;
  int _empty = 0; // polls without any caption text
  // phone-side transcript (Android 13+), for streams without YouTube captions
  static const _asr = MethodChannel('ls/asr');
  static const _asrEvents = EventChannel('ls/asr/events');
  StreamSubscription? _asrSub;
  bool _phone = false, _asrOk = false;
  String _partial = '';
  String? _asrError;

  static const _read = '''(function(){try{
var d=document.getElementsByTagName('iframe')[0].contentWindow.document;
if(!d.getElementById('ls-hide')){var s=d.createElement('style');s.id='ls-hide';
s.textContent='.ytp-caption-window-container{opacity:0!important}';d.head.appendChild(s);}
try{player.loadModule('captions');player.setOption('captions','track',{languageCode:'pt'});}catch(e){}
return JSON.stringify(Array.from(d.querySelectorAll('.caption-visual-line')).map(function(e){return e.textContent;}));
}catch(e){return '[]';}})()''';

  @override
  void initState() {
    super.initState();
    player = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(enableCaption: true, captionLanguage: 'pt', showFullscreenButton: true, strictRelatedVideos: true),
    );
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    _asr.invokeMethod<bool>('supported').then((v) => setState(() => _asrOk = v ?? false), onError: (_) {});
  }

  Future<void> _startPhone() async {
    final rec = AudioRecorder();
    final mic = await rec.hasPermission(); // Android requires it for any audio capture, even of our own playback
    rec.dispose();
    if (!mic) return;
    _asrSub ??= _asrEvents.receiveBroadcastStream().listen((e) {
      if (!mounted || e is! Map) return;
      setState(() {
        if (e['partial'] case final String p) _partial = p;
        if (e['final'] case final String f) {
          lines.add(f);
          _partial = '';
        }
        if (e.containsKey('stopped')) _phone = false;
        if (e['error'] case final String err) {
          _asrError = switch (err) {
            'language' => 'This phone has no Portuguese speech recognition. Add "Português (Portugal)" in Settings → System → Languages → Speech.',
            'capture' => "Android didn't allow capturing the stream's sound.",
            _ => null, // transient: it keeps listening
          };
        }
      });
      _toEnd();
    });
    final ok = await _asr.invokeMethod<bool>('start', {'language': 'pt-PT'}) ?? false;
    if (mounted) setState(() => _phone = ok);
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _tick() async {
    Object? r;
    try {
      r = await player.webViewController.runJavaScriptReturningResult(_read);
    } catch (_) {
      return;
    }
    // Android returns the JSON string itself JSON-encoded
    var s = r is String ? r : '$r';
    if (s.startsWith('"')) s = jsonDecode(s) as String;
    final now = [for (final l in (jsonDecode(s) as List)) if (l is String && l.trim().isNotEmpty) l.replaceAll(RegExp(r'\s+'), ' ').trim()];
    if (!mounted) return;
    if (now.isEmpty) {
      if (++_empty == 40) setState(() {}); // ~20 s without captions: show the hint
      return;
    }
    _empty = 0;
    if (!_phone && merge(lines, now)) {
      setState(() {});
      _toEnd();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _asrSub?.cancel();
    if (_phone) _asr.invokeMethod('stop').ignore();
    player.close();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final store = widget.store;
    final shown = [...lines, if (_partial.isNotEmpty) _partial];
    return Scaffold(
      appBar: AppBar(title: Row(children: [const Icon(Icons.circle, color: Colors.red, size: 12), const SizedBox(width: 8), Expanded(child: Text(widget.title))])),
      body: Column(children: [
        YoutubePlayer(controller: player, aspectRatio: 16 / 9),
        Container(
          width: double.infinity,
          color: cs.surfaceContainerHighest,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text('Live transcript · speech recognition, may contain mistakes · tap a word',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ),
        if (_asrOk && (_phone || (_empty >= 16 && lines.isEmpty)))
          ListTile(
            dense: true,
            leading: Icon(_phone ? Icons.graphic_eq : Icons.hearing, color: cs.primary),
            title: Text(_phone ? 'Transcribing on this phone' : 'No YouTube captions: transcribe on this phone?'),
            subtitle: Text(_asrError ?? "Android's speech recognition listens to the stream's sound (not the microphone)"),
            trailing: _phone
                ? TextButton(onPressed: () => _asr.invokeMethod('stop'), child: const Text('Stop'))
                : FilledButton(onPressed: _startPhone, child: const Text('Start')),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _phone ? 'Listening…' : (_empty >= 40 ? 'No live captions on this stream right now. YouTube only captions some live streams.' : 'Waiting for speech…'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: shown.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SubtitleLine(
                      shown[i],
                      size: i == shown.length - 1 ? 20 : 16,
                      store: store,
                      align: TextAlign.start,
                      color: i == shown.length - 1 ? cs.onSurface : cs.onSurfaceVariant,
                      onWord: (w, _) {
                        player.pauseVideo();
                        showWordSheet(context, store: store, word: w, context_: shown[i]).then((_) => player.playVideo());
                      },
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}

/// Adds the caption lines on screen ([now]) to the transcript. Live captions grow word by word and scroll up,
/// so a visible line either extends one of the last lines, repeats it, or is new. Returns whether anything changed.
bool merge(List<String> lines, List<String> now) {
  var changed = false;
  for (final v in now) {
    final from = lines.length > 3 ? lines.length - 3 : 0;
    final i = lines.indexWhere((s) => v == s || v.startsWith(s) || s.startsWith(v), from);
    if (i < 0) {
      lines.add(v);
      changed = true;
    } else if (v.length > lines[i].length) {
      lines[i] = v;
      changed = true;
    }
  }
  if (lines.length > 300) lines.removeRange(0, lines.length - 300);
  return changed;
}
