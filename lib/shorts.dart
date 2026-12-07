import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'data.dart';
import 'home.dart';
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
        itemBuilder: (_, i) => i == index
            ? _ShortPlayer(
                key: ValueKey(list[i].key),
                store: widget.store,
                clip: list[i],
                onEnded: () => pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut),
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
  const _ShortPlayer({super.key, required this.store, required this.clip, required this.onEnded});

  @override
  State<_ShortPlayer> createState() => _ShortPlayerState();
}

class _ShortPlayerState extends State<_ShortPlayer> with CaptionSync {
  bool paused = false, ended = false;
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
    player.listen((val) {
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
  Widget build(BuildContext context) {
    final current = cue >= 0 && cue < cues.length ? cues[cue] : null;
    final playerBox = IgnorePointer(
      child: YoutubePlayer(controller: player, aspectRatio: v.short ? 9 / 16 : 16 / 9, enableFullScreenOnVerticalDrag: false, autoFullScreen: false, backgroundColor: Colors.black),
    );
    final subtitle = current == null
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
            child: SubtitleLine(current.text, size: store.subtitleSize + 2, store: store, onWord: (w) => tapWord(store, v.id, w, current)),
          );
    return Stack(fit: StackFit.expand, children: [
      // behind everything: tap anywhere that is not a word to play/pause
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => paused ? player.playVideo() : player.pauseVideo()),
      if (v.short) ...[
        Center(child: playerBox),
        Align(alignment: const Alignment(0, 0.42), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: subtitle)),
      ] else
        // clips of 16:9 videos: player on top, a big subtitle area under it
        Column(children: [
          const SizedBox(height: 56),
          playerBox,
          Padding(padding: const EdgeInsets.fromLTRB(16, 24, 16, 0), child: subtitle),
        ]),
      IgnorePointer(
        child: AnimatedOpacity(
          opacity: paused ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: const Center(child: Icon(Icons.play_arrow_rounded, size: 84, color: Colors.white70)),
        ),
      ),
      // title / channel
      Positioned(
        left: 14,
        right: 80,
        bottom: 20,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('@${v.channel.replaceAll(' ', '')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14)),
          if (!v.short) ...[
            const SizedBox(height: 4),
            Text('Clip · ${_ts(clip.startMs)}–${_ts(clip.endMs)} · ${v.level}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [for (final t in v.topics.take(2)) Text('#${t.replaceAll(RegExp(r'[^A-Za-z]'), '')}', style: const TextStyle(color: Colors.white70, fontSize: 12))]),
        ]),
      ),
      // side actions
      Positioned(
        right: 8,
        bottom: 24,
        child: Column(children: [
          _Action(Icons.replay, 'Line', () => seekCue(cue < 0 ? 0 : cue)),
          _Action(v.short ? Icons.subject : Icons.open_in_full, v.short ? 'Transcript' : 'Full video', () async {
            await player.pauseVideo();
            if (context.mounted) await openVideo(context, store, v, startMs: clip.startMs);
          }),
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
        padding: const EdgeInsets.only(top: 16),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Column(children: [
            CircleAvatar(radius: 24, backgroundColor: Colors.white24, child: Icon(icon, color: Colors.white)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
          ]),
        ),
      );
}

String _ts(int ms) => '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
