import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart' show AudioPlayer, DeviceFileSource;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'data.dart';
import 'tiktok.dart';

final _audio = AudioPlayer();

Future<void> _playFile(String path) async {
  await _audio.stop();
  await _audio.play(DeviceFileSource(path));
}

/// Pronunciation of a saved word: its own few hundred ms of the video it was saved from, adjustable,
/// or the user's own recording instead. Reset goes back to the clip (and deletes the recording, after a warning).
Future<void> openPronunciation(BuildContext context, Store store, SavedWord w) =>
    Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => PronunciationPage(store: store, word: w)));

class PronunciationPage extends StatefulWidget {
  final Store store;
  final SavedWord word;
  const PronunciationPage({super.key, required this.store, required this.word});

  @override
  State<PronunciationPage> createState() => _PronunciationPageState();
}

class _PronunciationPageState extends State<PronunciationPage> {
  final _clip = GlobalKey<_ClipPlayerState>();
  SavedWord get w => widget.word;
  Video? get video => w.videoId == null ? null : widget.store.byId(w.videoId!);
  bool get hasVoice => w.voice != null && File(w.voice!).existsSync();

  @override
  void initState() {
    super.initState();
    if (hasVoice) _playFile(w.voice!);
  }

  @override
  void dispose() {
    _audio.stop();
    super.dispose();
  }

  void _adjust({int start = 0, int end = 0}) {
    final (s, e) = w.clip!;
    final ns = (s + start).clamp(0, e - 100), ne = (e + end).clamp(ns + 100, ns + 4000);
    setState(() => w.clip = (ns, ne));
    widget.store.persistWords();
    _clip.currentState?.play();
  }

  Future<void> _record() async {
    final path = await showDialog<String>(context: context, barrierDismissible: false, builder: (_) => _RecordDialog(word: w.word));
    if (path == null || !mounted) return;
    final old = w.voice;
    setState(() => w.voice = path);
    widget.store.persistWords();
    if (old != null && old != path) File(old).delete().ignore();
  }

  Future<void> _reset() async {
    if (hasVoice) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: Theme.of(ctx).colorScheme.error, size: 36),
          title: const Text('Go back to the clip?'),
          content: Text('Your recording of "${w.word}" will be deleted. This can\'t be undone.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep recording')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error, foregroundColor: Theme.of(ctx).colorScheme.onError),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete and reset'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _audio.stop();
    if (w.voice case final v?) File(v).delete().ignore();
    setState(() {
      w.voice = null;
      w.clip = w.clip0;
    });
    widget.store.persistWords();
    _clip.currentState?.play();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final v = video;
    final clip = w.clip;
    final changed = hasVoice || (w.clip0 != null && w.clip != w.clip0);
    return Scaffold(
      appBar: AppBar(title: Text('Pronunciation · ${w.word}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (hasVoice) ...[
          _header('Your recording', Icons.mic, cs),
          Card(
            child: ListTile(
              leading: IconButton.filled(onPressed: () => _playFile(w.voice!), icon: Icon(Icons.play_arrow, color: cs.onPrimary)), // ListTile would grey it out
              title: Text(w.word, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              subtitle: const Text('Used instead of the clip'),
              trailing: TextButton.icon(onPressed: _record, icon: const Icon(Icons.mic), label: const Text('Re-record')),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (v != null && clip != null) ...[
          _header(hasVoice ? 'From the clip (not used while you have a recording)' : 'From the clip', Icons.movie, cs),
          _ClipPlayer(key: _clip, video: v, clip: clip, autoplay: !hasVoice),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton.tonalIcon(onPressed: () => _clip.currentState?.play(), icon: const Icon(Icons.replay), label: const Text('Play again')),
            const Spacer(),
            Text('${((clip.$2 - clip.$1) / 1000).toStringAsFixed(1)} s', style: TextStyle(color: cs.onSurfaceVariant)),
          ]),
          const SizedBox(height: 8),
          Text('Cut off or wrong word? Move the start or end:', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _nudge('Start', () => _adjust(start: -100), () => _adjust(start: 100)),
            _nudge('End', () => _adjust(end: -100), () => _adjust(end: 100)),
          ]),
        ] else
          Text(w.videoId == null ? 'This word was saved without a video.' : 'This word was saved before clip pronunciations existed, or its video is gone.',
              style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 20),
        if (!hasVoice)
          FilledButton.icon(onPressed: _record, icon: const Icon(Icons.mic), label: const Text('Record your own pronunciation')),
        const SizedBox(height: 8),
        if (changed)
          OutlinedButton.icon(
            onPressed: _reset,
            icon: const Icon(Icons.restore),
            label: Text(hasVoice ? 'Reset to the clip (deletes your recording)' : 'Reset to the original cut'),
          ),
      ]),
    );
  }

  Widget _header(String t, IconData i, ColorScheme cs) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [Icon(i, size: 18, color: cs.primary), const SizedBox(width: 6), Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)))]),
      );

  Widget _nudge(String label, VoidCallback earlier, VoidCallback later) => Row(children: [
        IconButton.outlined(tooltip: '$label earlier', onPressed: earlier, icon: const Icon(Icons.remove)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(label)),
        IconButton.outlined(tooltip: '$label later', onPressed: later, icon: const Icon(Icons.add)),
      ]);
}

/// Plays only [clip] of the video: seeks to its start and pauses after its length once playback has really started.
class _ClipPlayer extends StatefulWidget {
  final Video video;
  final (int, int) clip;
  final bool autoplay;
  const _ClipPlayer({super.key, required this.video, required this.clip, required this.autoplay});

  @override
  State<_ClipPlayer> createState() => _ClipPlayerState();
}

class _ClipPlayerState extends State<_ClipPlayer> {
  YoutubePlayerController? yt;
  TikTokPlayer? tt;
  Timer? _stop;
  bool _armed = false, _ttReady = false;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    final v = widget.video;
    if (v.tiktok) {
      tt = TikTokPlayer(v.id, onEvent: (type, value) {
        switch (type) {
          case 'onPlayerReady':
            _ttReady = true;
            tt!.unMute();
            if (widget.autoplay) play();
          case 'onCurrentTime' when value is Map && value['currentTime'] is num:
            _started(((value['currentTime'] as num) * 1000).round());
        }
      });
    } else {
      yt = YoutubePlayerController.fromVideoId(
        videoId: v.id,
        autoPlay: widget.autoplay,
        startSeconds: widget.clip.$1 / 1000,
        params: const YoutubePlayerParams(showControls: false, enableCaption: false, pointerEvents: PointerEvents.none, strictRelatedVideos: true, showVideoAnnotations: false),
      );
      _armed = widget.autoplay;
      _sub = yt!.videoStateStream.listen((s) {
        if (yt!.value.playerState == PlayerState.playing) {
          _started(s.position.inMilliseconds);
          yt!.webViewController.runJavaScript("try{player.unloadModule('captions');}catch(e){}").catchError((_) {});
        }
      });
    }
  }

  void _started(int pos) {
    final (s, e) = widget.clip;
    if (!_armed || pos < s - 250 || pos > e) return; // still seeking
    _armed = false;
    _stop = Timer(Duration(milliseconds: (e - pos).clamp(50, 4000)), () => tt != null ? tt!.pause() : yt?.pauseVideo());
  }

  Future<void> play() async {
    _stop?.cancel();
    _armed = true;
    final s = widget.clip.$1;
    if (tt != null) {
      if (!_ttReady) return;
      await tt!.seekMs(s);
      await tt!.play();
    } else {
      await yt!.seekTo(seconds: s / 1000, allowSeekAhead: true);
      await yt!.playVideo();
    }
  }

  @override
  void didUpdateWidget(_ClipPlayer old) {
    super.didUpdateWidget(old);
    if (old.clip != widget.clip) _stop?.cancel();
  }

  @override
  void dispose() {
    _stop?.cancel();
    _sub?.cancel();
    yt?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.video.short || widget.video.tiktok;
    final view = tt != null
        ? IgnorePointer(child: tt!.view())
        : IgnorePointer(child: YoutubePlayer(controller: yt!, aspectRatio: vertical ? 9 / 16 : 16 / 9, enableFullScreenOnVerticalDrag: false, autoFullScreen: false));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: AspectRatio(aspectRatio: vertical ? 9 / 16 : 16 / 9, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: view)),
      ),
    );
  }
}

/// Records up to 10 s from the microphone into the app's private files. Returns the file path, or null.
class _RecordDialog extends StatefulWidget {
  final String word;
  const _RecordDialog({required this.word});

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  final _rec = AudioRecorder();
  String? path;
  bool recording = false;
  String? error;
  Timer? _limit;

  Future<void> _start() async {
    if (!await _rec.hasPermission()) {
      setState(() => error = 'Microphone permission is needed to record. You can allow it in Android settings.');
      return;
    }
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/voice');
    await dir.create(recursive: true);
    // file name from the time only: no user text in paths
    final p = '${dir.path}/w${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1, bitRate: 64000), path: p);
    _limit = Timer(const Duration(seconds: 10), _stopRec);
    setState(() {
      recording = true;
      error = null;
      if (path case final old?) File(old).delete().ignore(); // a retake replaces the previous take
      path = null;
    });
  }

  Future<void> _stopRec() async {
    _limit?.cancel();
    final p = await _rec.stop();
    if (!mounted) return;
    setState(() {
      recording = false;
      path = p;
    });
    if (p != null) _playFile(p);
  }

  void _discard() {
    if (path case final p?) File(p).delete().ignore();
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _limit?.cancel();
    _rec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('Say "${widget.word}"'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton.filled(
          iconSize: 48,
          style: IconButton.styleFrom(backgroundColor: recording ? cs.error : cs.primary),
          onPressed: recording ? _stopRec : _start,
          icon: Icon(recording ? Icons.stop : Icons.mic),
        ),
        const SizedBox(height: 8),
        Text(recording ? 'Recording… tap to stop (max 10 s)' : (path == null ? 'Tap to record' : 'Listen back, then save or try again')),
        if (path != null) TextButton.icon(onPressed: () => _playFile(path!), icon: const Icon(Icons.play_arrow), label: const Text('Play my recording')),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: cs.error))),
      ]),
      actions: [
        TextButton(onPressed: recording ? null : _discard, child: const Text('Cancel')),
        FilledButton(onPressed: path == null || recording ? null : () => Navigator.pop(context, path), child: const Text('Use this recording')),
      ],
    );
  }
}
