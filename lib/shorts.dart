import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'data.dart';
import 'home.dart';
import 'tiktok.dart';
import 'watch.dart';
import 'widgets.dart';
import 'word_sheet.dart';

/// Vertical doomscroll. Only the visible page owns a WebView player; the rest are thumbnails (RAM).
class ShortsPage extends StatefulWidget {
  final Store store;
  final String? startId;
  const ShortsPage({super.key, required this.store, this.startId});

  @override
  State<ShortsPage> createState() => _ShortsPageState();
}

class _ShortsPageState extends State<ShortsPage> {
  late final List<Clip> list;
  late final PageController pages;
  int index = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.store;
    list = s.shortsFeed();
    final start = list.indexWhere((c) => c.key == widget.startId);
    if (start > 0) list.insert(0, list.removeAt(start));
    pages = PageController();
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) return const Center(child: Text('No shorts yet'));
    return ColoredBox(
      color: Colors.black,
      child: PageView.builder(
        controller: pages,
        scrollDirection: Axis.vertical,
        itemCount: list.length,
        onPageChanged: (i) => setState(() => index = i),
        itemBuilder: (_, i) => i == index && list[i].video.tiktok
            ? TikTokShort(
                key: ValueKey(list[i].key),
                store: widget.store,
                clip: list[i],
                onEnded: () => pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
              )
            : i == index
            ? _ShortPlayer(
                key: ValueKey(list[i].key),
                store: widget.store,
                clip: list[i],
                onEnded: () => pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
                onSwipe: (up) => up
                    ? pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut)
                    : pages.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
              )
            : Center(child: AspectRatio(aspectRatio: list[i].video.short ? 9 / 16 : 16 / 9, child: VideoThumb(list[i].video))),
      ),
    );
  }
}

class _ShortPlayer extends StatefulWidget {
  final Store store;
  final Clip clip;
  final VoidCallback onEnded;
  final void Function(bool up) onSwipe;
  const _ShortPlayer({super.key, required this.store, required this.clip, required this.onEnded, required this.onSwipe});

  @override
  State<_ShortPlayer> createState() => _ShortPlayerState();
}

class _ShortPlayerState extends State<_ShortPlayer> with CaptionSync, YoutubeSync {
  bool paused = false, ended = false, _gesturesHooked = false;
  Clip get clip => widget.clip;
  Video get v => clip.video;
  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    player = YoutubePlayerController.fromVideoId(
      videoId: v.id,
      autoPlay: true,
      startSeconds: clip.startMs / 1000,
      endSeconds: clip.endMs == 0 ? null : clip.endMs / 1000,
      params: const YoutubePlayerParams(
        showControls: false,
        enableCaption: false,
        pointerEvents: PointerEvents.none, // swipes and taps belong to Flutter
        showVideoAnnotations: false,
        strictRelatedVideos: true,
      ),
    );
    // The video's WebView sits in an overlay above the PageView and swallows touches,
    // so swipes/taps on the video are detected in the page and sent back here.
    player.webViewController.addJavaScriptChannel('LsGesture', onMessageReceived: (m) {
      if (!mounted) return;
      switch (m.message) {
        case 'up' || 'down':
          widget.onSwipe(m.message == 'up');
        case 'tap':
          paused ? player.playVideo() : player.pauseVideo();
      }
    });
    player.listen((val) {
      if (val.playerState == PlayerState.playing && !_gesturesHooked) {
        _gesturesHooked = true;
        player.webViewController.runJavaScript(_gestureJs).catchError((_) {});
      }
      final p = val.playerState == PlayerState.paused;
      if (p != paused && mounted) setState(() => paused = p);
      if (val.playerState == PlayerState.ended && !ended) {
        ended = true;
        widget.onEnded();
      }
    });
    store.clipSeen(clip);
    store.subtitles(v.id).then((c) {
      if (mounted) setState(() => cues = c);
    });
    startSync();
  }

  @override
  void dispose() {
    stopSync();
    player.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ShortLayout(
        sync: this,
        store: store,
        clip: clip,
        paused: paused,
        // The player's WebView is drawn in an overlay above the page, so nothing may sit on top of it.
        player: IgnorePointer(
          child: YoutubePlayer(controller: player, aspectRatio: v.short ? 9 / 16 : 16 / 9, enableFullScreenOnVerticalDrag: false, autoFullScreen: false, backgroundColor: Colors.black),
        ),
        onOpen: () async {
          await player.pauseVideo();
          if (context.mounted) await openVideo(context, store, v, startMs: clip.startMs);
        },
      );
}

/// A TikTok video in the Shorts feed (or alone, from Home). Whole video, Whisper subtitles.
class TikTokShort extends StatefulWidget {
  final Store store;
  final Clip clip;
  final VoidCallback? onEnded;
  const TikTokShort({super.key, required this.store, required this.clip, this.onEnded});

  @override
  State<TikTokShort> createState() => _TikTokShortState();
}

class _TikTokShortState extends State<TikTokShort> with CaptionSync {
  late final TikTokPlayer tt;
  bool playing = false, started = false, ended = false;
  Video get v => widget.clip.video;

  @override
  Future<void> seekMs(int ms) => tt.seekMs(ms);
  @override
  Future<void> play() => tt.play();
  @override
  Future<void> pause() => tt.pause();
  @override
  bool get isPlaying => playing;

  @override
  void initState() {
    super.initState();
    tt = TikTokPlayer(v.id, onEvent: (type, value) {
      if (!mounted) return;
      switch (type) {
        case 'onPlayerReady':
          tt.unMute();
          tt.play();
        case 'onCurrentTime' when value is Map && value['currentTime'] is num:
          onPosition(((value['currentTime'] as num) * 1000).round());
        case 'onStateChange' when value is num:
          // -1 init, 0 ended, 1 playing, 2 paused, 3 buffering
          final p = value == 1;
          onPlaying(p);
          if (p != playing || (p && !started)) {
            setState(() {
              playing = p;
              started |= p;
            });
          }
          if (value == 0 && !ended) {
            ended = true;
            widget.onEnded?.call();
          }
      }
    });
    widget.store.clipSeen(widget.clip);
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.store.watched(v.id));
    widget.store.subtitles(v.id).then((c) {
      if (mounted) setState(() => cues = c);
    });
  }

  @override
  void dispose() {
    stopSync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ShortLayout(
        sync: this,
        store: widget.store,
        clip: widget.clip,
        paused: started && !playing,
        // A normal platform view: Flutter gets the swipes, our tap toggles play.
        player: AspectRatio(aspectRatio: 9 / 16, child: IgnorePointer(child: tt.view())),
        onOpen: () => _transcript(context),
      );

  void _transcript(BuildContext context) => showModalBottomSheet(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          builder: (_, scroll) => ListView.builder(
            controller: scroll,
            itemCount: cues.length,
            itemBuilder: (context, i) => ListTile(
              leading: Text(_ts(cues[i].start), style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 12)),
              title: SubtitleLine(cues[i].text,
                  size: 15, store: widget.store, align: TextAlign.start, color: Theme.of(context).colorScheme.onSurface,
                  onWord: (w, j) => tapWord(widget.store, v.id, w, cues[i], j)),
              onTap: () {
                Navigator.pop(context);
                seekCue(i);
              },
            ),
          ),
        ),
      );
}

/// Opens one TikTok video full screen (from Home or search).
Future<void> openTikTok(BuildContext context, Store store, Video v) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: TikTokShort(store: store, clip: Clip(v, 0, 0, v.title)),
        ),
      ),
    );

/// Shorts page layout: player, then the subtitle, then info and actions, one below the other.
class _ShortLayout extends StatelessWidget {
  final CaptionSync sync;
  final Store store;
  final Clip clip;
  final bool paused;
  final Widget player;
  final VoidCallback onOpen;
  const _ShortLayout({required this.sync, required this.store, required this.clip, required this.paused, required this.player, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final v = clip.video, cues = sync.cues, cue = sync.cue;
    final current = cue >= 0 && cue < cues.length ? cues[cue] : null;
    void toggle() => paused || !sync.isPlaying ? sync.play() : sync.pause();
    final subtitle = current == null
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
            child: SubtitleLine(current.text,
                size: store.subtitleSize + 2, store: store, cue: current, pos: sync.pos, onWord: (w, i) => sync.tapWord(store, v.id, w, current, i)),
          );
    return Column(children: [
      Expanded(
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: toggle, child: Center(child: player)),
      ),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: toggle,
        child: Container(
          constraints: const BoxConstraints(minHeight: 120),
          alignment: Alignment.center,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (paused)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.pause_circle_filled, size: 18, color: Colors.white54),
                  SizedBox(width: 4),
                  Text('Paused · tap the video to play', style: TextStyle(color: Colors.white54, fontSize: 12)),
                ]),
              ),
            subtitle,
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 8, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(v.tiktok ? '@${v.user} · TikTok' : '@${v.channel.replaceAll(' ', '')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13)),
              const SizedBox(height: 2),
              Text(
                [if (!v.short) 'Clip ${_ts(clip.startMs)}–${_ts(clip.endMs)}', v.level, for (final t in v.topics.take(2)) '#${t.replaceAll(RegExp(r'[^A-Za-z]'), '')}'].join(' · '),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              if (v.online && v.tiktok)
                const Text('No subtitles for this TikTok yet', style: TextStyle(color: Colors.amberAccent, fontSize: 12))
              else if (v.auto)
                const Text('Auto subtitles · may contain mistakes', style: TextStyle(color: Colors.amberAccent, fontSize: 12)),
            ]),
          ),
          ListenableBuilder(
            listenable: store,
            builder: (_, _) {
              final c = store.creatorOf(v), on = store.isSubscribed(c.id);
              return _Action(on ? Icons.check : Icons.person_add_alt, on ? 'Following' : 'Follow', () => on ? store.unsubscribe(c.id) : store.subscribe(c));
            },
          ),
          _Action(Icons.replay, 'Line', () => sync.seekCue(cue < 0 ? 0 : cue)),
          _Action(v.short ? Icons.subject : Icons.open_in_full, v.short ? 'Transcript' : 'Full', onOpen),
          _Action(Icons.volume_up, 'Speak', current == null ? null : () => speak(current.text)),
        ]),
      ),
    ]);
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Action(this.icon, this.label, this.onTap);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Column(children: [
            CircleAvatar(radius: 21, backgroundColor: Colors.white24, child: Icon(icon, color: Colors.white, size: 20)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
          ]),
        ),
      );
}

String _ts(int ms) => '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

const _gestureJs = '''
if (!window.__lsg) { window.__lsg = 1; var y0 = 0, x0 = 0, t0 = 0;
  document.addEventListener('touchstart', function (e) { var t = e.touches[0]; y0 = t.clientY; x0 = t.clientX; t0 = Date.now(); }, {passive: true, capture: true});
  document.addEventListener('touchend', function (e) { var t = e.changedTouches[0], dy = t.clientY - y0, dx = t.clientX - x0;
    if (Math.abs(dy) > 60 && Math.abs(dy) > Math.abs(dx)) LsGesture.postMessage(dy < 0 ? 'up' : 'down');
    else if (Math.abs(dy) < 12 && Math.abs(dx) < 12 && Date.now() - t0 < 400) LsGesture.postMessage('tap');
  }, {passive: true, capture: true});
}''';
