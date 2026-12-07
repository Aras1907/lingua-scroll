import 'dart:async';

import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'data.dart';
import 'widgets.dart';
import 'word_sheet.dart';

/// Tracks which subtitle line is on screen for a playing YouTube controller.
mixin CaptionSync<T extends StatefulWidget> on State<T> {
  late YoutubePlayerController player;
  List<Cue> cues = const [];
  int cue = -1;
  StreamSubscription? _sub, _stateSub;
  bool _pausedForWord = false;

  void startSync() {
    // YouTube may still draw its own (sometimes auto-translated) captions; ours replace them.
    _stateSub = player.stream.listen((v) {
      if (v.playerState == PlayerState.playing) {
        player.webViewController
            .runJavaScript("try{player.unloadModule('captions');player.unloadModule('cc');}catch(e){}")
            .catchError((_) {});
      }
    });
    _sub = player.videoStateStream.listen((s) {
      final i = cueAt(cues, s.position.inMilliseconds);
      if (i != cue && mounted) setState(() => cue = i);
    });
  }

  Future<void> seekCue(int i) async {
    if (i < 0 || i >= cues.length) return;
    setState(() => cue = i);
    await player.seekTo(seconds: cues[i].start / 1000, allowSeekAhead: true);
    await player.playVideo();
  }

  Future<void> tapWord(Store store, String videoId, String word, Cue c) async {
    final wasPlaying = player.value.playerState == PlayerState.playing;
    if (wasPlaying) {
      _pausedForWord = true;
      await player.pauseVideo();
    }
    if (!mounted) return;
    await showWordSheet(context,
        store: store, word: word, context_: c.text, videoId: videoId, atMs: c.start, onReplay: () {
      _pausedForWord = false;
      seekCue(cues.indexOf(c));
    });
    if (_pausedForWord && mounted) {
      _pausedForWord = false;
      await player.playVideo();
    }
  }

  void stopSync() {
    _sub?.cancel();
    _stateSub?.cancel();
  }
}

/// Index of the cue showing at [ms], or -1 between lines. Binary search: called every 100 ms.
int cueAt(List<Cue> cues, int ms) {
  var lo = 0, hi = cues.length - 1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (cues[mid].end <= ms) {
      lo = mid + 1;
    } else if (cues[mid].start > ms) {
      hi = mid - 1;
    } else {
      return mid;
    }
  }
  return -1;
}

class WatchPage extends StatefulWidget {
  final Store store;
  final Video video;
  final int startMs;
  const WatchPage({super.key, required this.store, required this.video, this.startMs = 0});

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> with CaptionSync {
  final _scroll = ScrollController();
  bool showTranscript = true;
  double speed = 1;
  int lastShown = -1;

  Video get v => widget.video;
  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    player = YoutubePlayerController.fromVideoId(
      videoId: v.id,
      autoPlay: true,
      startSeconds: widget.startMs / 1000,
      params: const YoutubePlayerParams(
        showFullscreenButton: true,
        enableCaption: false, // our own tappable subtitles replace YouTube's
        strictRelatedVideos: true,
        showVideoAnnotations: false,
        interfaceLanguage: 'pt',
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => store.watched(v.id)); // not during build
    store.subtitles(v.id).then((c) {
      if (mounted) setState(() => cues = c);
    });
    startSync();
  }

  @override
  void dispose() {
    stopSync();
    player.close();
    _scroll.dispose();
    super.dispose();
  }

  Cue? get current => cue >= 0 && cue < cues.length ? cues[cue] : null;

  void _setSpeed() {
    const speeds = [1.0, 0.75, 0.5, 1.25];
    speed = speeds[(speeds.indexOf(speed) + 1) % speeds.length];
    player.setPlaybackRate(speed);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final related = showTranscript ? const <Video>[] : store.related(v).take(20).toList();
    // keep the active transcript line in view
    if (showTranscript && cue >= 0 && cue != lastShown && _scroll.hasClients) {
      lastShown = cue;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo((cue * 64.0 - 80).clamp(0, _scroll.position.maxScrollExtent),
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });
    }
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          YoutubePlayer(
            controller: player,
            controlsBuilder: (context, full) => full && current != null
                ? Align(
                    alignment: const Alignment(0, 0.72),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      color: Colors.black54,
                      child: SubtitleLine(current!.text, size: store.subtitleSize + 2, store: store, onWord: (w) => tapWord(store, v.id, w, current!)),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          // live subtitle panel
          Container(
            width: double.infinity,
            color: Colors.black,
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Column(children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 120),
                child: current == null
                    ? const SizedBox(height: 40, key: ValueKey(-1))
                    : SubtitleLine(current!.text,
                        key: ValueKey(cue), size: store.subtitleSize, store: store, onWord: (w) => tapWord(store, v.id, w, current!)),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(tooltip: 'Previous line', onPressed: () => seekCue(cue <= 0 ? 0 : cue - 1), icon: const Icon(Icons.skip_previous, color: Colors.white70)),
                IconButton(tooltip: 'Replay line', onPressed: () => seekCue(cue < 0 ? 0 : cue), icon: const Icon(Icons.replay, color: Colors.white70)),
                IconButton(tooltip: 'Next line', onPressed: () => seekCue(cue + 1), icon: const Icon(Icons.skip_next, color: Colors.white70)),
                TextButton(onPressed: _setSpeed, child: Text('${speed}x', style: const TextStyle(color: Colors.white70))),
              ]),
            ]),
          ),
          Expanded(
            child: CustomScrollView(controller: showTranscript ? _scroll : null, slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(v.title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text('${v.channel} · ${v.length} · ${v.wpm} words/min', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      v.auto
                          ? const Pill(icon: Icons.auto_awesome, label: 'Auto subtitles: may contain mistakes')
                          : const Pill(icon: Icons.verified, label: 'Human subtitles'),
                      Pill(label: v.level),
                      for (final t in v.topics) Pill(label: t),
                    ]),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('Transcript'), icon: Icon(Icons.subject)),
                        ButtonSegment(value: false, label: Text('Up next'), icon: Icon(Icons.playlist_play)),
                      ],
                      selected: {showTranscript},
                      onSelectionChanged: (s) => setState(() => showTranscript = s.first),
                    ),
                  ]),
                ),
              ),
              if (showTranscript)
                SliverList.builder(
                  itemCount: cues.length,
                  itemBuilder: (_, i) => InkWell(
                    onTap: () => seekCue(i),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      color: i == cue ? cs.primaryContainer.withValues(alpha: 0.35) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: 48,
                          child: Text(_ts(cues[i].start), style: TextStyle(color: cs.primary, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
                        ),
                        Expanded(
                          child: SubtitleLine(cues[i].text,
                              size: 15, store: store, align: TextAlign.start, color: cs.onSurface, onWord: (w) => tapWord(store, v.id, w, cues[i])),
                        ),
                      ]),
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: related.length,
                  itemBuilder: (_, i) {
                    final o = related[i];
                    return VideoRow(
                      video: o,
                      onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => WatchPage(store: store, video: o))),
                    );
                  },
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  String _ts(int ms) => '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
}
