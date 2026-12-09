import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'data.dart';
import 'pronounce.dart';
import 'home.dart';
import 'quiz.dart';
import 'sync.dart';
import 'word_sheet.dart';

class VocabPage extends StatefulWidget {
  final Store store;
  const VocabPage({super.key, required this.store});

  @override
  State<VocabPage> createState() => _VocabPageState();
}

class _VocabPageState extends State<VocabPage> {
  String q = '';
  Store get store => widget.store;

  Future<void> _export(ExportFormat f, {bool copy = false}) async {
    final text = exportWords(store.words, f);
    if (copy) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
      return;
    }
    // app-private temp dir: nothing is written to shared storage unless the user picks a target
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/portuguese_words.${f.ext}');
    await file.writeAsString(text);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'My Portuguese words (${f.label})'));
  }

  void _exportSheet() => showModalBottomSheet(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Export saved words', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            for (final f in ExportFormat.values)
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: Text(f.label),
                subtitle: f == ExportFormat.anki ? const Text('Anki: File › Import, fields separated by Tab') : null,
                trailing: IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _export(f, copy: true);
                  },
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _export(f);
                },
              ),
          ]),
        ),
      );

  /// Flashcard tests: multiple choice on saved words, or on new words from the videos you watched.
  Widget _testCard() => Card(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.quiz_outlined), SizedBox(width: 8), Text('Flashcard test', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))]),
            const SizedBox(height: 4),
            const Text('Pick the meaning or the word that fits, or see the English and type the Portuguese, with hints.'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonal(
                onPressed: store.words.length < 4 ? null : () => openQuiz(context, store, 'Test: my words', Future.value(savedQuizWords(store))),
                child: const Text('My words'),
              ),
              FilledButton.tonal(
                onPressed: store.words.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => TypeQuizPage(store: store))),
                child: const Text('Type the answer'),
              ),
              FilledButton.tonal(
                onPressed: () => openQuiz(context, store, 'Test: words from my videos', contentQuizWords(store, quizVideoIds(store))),
                child: const Text('Words from my videos'),
              ),
            ]),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final due = store.due;
    final list = store.words.where((w) => q.isEmpty || w.word.contains(q) || w.meaning.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('My words', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Sync: cloud drive & Anki',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SyncPage(store: store))),
            icon: Icon(store.pref('syncUri') != null ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined),
          ),
          IconButton(tooltip: 'Export', onPressed: store.words.isEmpty ? null : _exportSheet, icon: const Icon(Icons.ios_share)),
        ],
      ),
      body: store.words.isEmpty
          ? ListView(padding: const EdgeInsets.all(32), children: [
              Icon(Icons.bookmark_add_outlined, size: 64, color: cs.onSurfaceVariant),
              const SizedBox(height: 12),
              const Text('No saved words yet', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('Tap any word in a subtitle, then press Save.\nIt will show up here for review and export.',
                  textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 24),
              _testCard(),
            ])
          : ListView(key: const PageStorageKey('vocab'), padding: const EdgeInsets.only(bottom: 24), children: [
              _testCard(),
              Card(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                color: cs.primaryContainer,
                child: ListTile(
                  leading: Icon(Icons.style, color: cs.onPrimaryContainer),
                  title: Text(due.isEmpty ? 'All caught up' : '${due.length} word${due.length == 1 ? '' : 's'} to review',
                      style: TextStyle(fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)),
                  subtitle: Text('${store.words.length} saved · spaced repetition', style: TextStyle(color: cs.onPrimaryContainer)),
                  trailing: FilledButton(
                    onPressed: due.isEmpty
                        ? null
                        : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReviewPage(store: store))).then((_) => setState(() {})),
                    child: const Text('Review'),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Filter words', isDense: true, border: OutlineInputBorder()),
                  onChanged: (v) => setState(() => q = v.toLowerCase().trim()),
                ),
              ),
              for (final w in list)
                Dismissible(
                  key: ValueKey(w.word),
                  direction: DismissDirection.endToStart,
                  background: Container(color: cs.error, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: Icon(Icons.delete, color: cs.onError)),
                  onDismissed: (_) {
                    store.unsave(w.word, keepVoice: true);
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(
                          content: Text('Removed "${w.word}"'),
                          action: SnackBarAction(label: 'Undo', onPressed: () => store.save(w)),
                        ))
                        .closed
                        .then((r) {
                      if (r != SnackBarClosedReason.action && !store.isSaved(w.word) && w.voice != null) File(w.voice!).delete().ignore();
                    });
                  },
                  child: ListTile(
                    title: Text(w.word, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${w.meaning}\n"${w.context}"', maxLines: 3, overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (w.voice != null || w.clip != null)
                        IconButton(
                          tooltip: 'Pronunciation',
                          icon: Icon(w.voice != null ? Icons.mic : Icons.record_voice_over),
                          onPressed: () => openPronunciation(context, store, w).then((_) => setState(() {})),
                        ),
                      if (w.videoId != null && store.byId(w.videoId!) != null)
                        IconButton(tooltip: 'Open video', icon: const Icon(Icons.play_circle_outline), onPressed: () => openVideo(context, store, store.byId(w.videoId!)!, startMs: w.atMs)),
                    ]),
                    onTap: () => showWordSheet(context, store: store, word: w.word, context_: w.context, videoId: w.videoId, atMs: w.atMs)
                        .then((_) => setState(() {})),
                  ),
                ),
            ]),
    );
  }
}

class ReviewPage extends StatefulWidget {
  final Store store;
  const ReviewPage({super.key, required this.store});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  late final List<SavedWord> queue = widget.store.due..shuffle();
  int i = 0;
  bool shown = false;

  void _grade(int g) {
    queue[i].review(g);
    widget.store.persistWords();
    if (g == 0) queue.add(queue[i]); // see it again this session
    setState(() {
      i++;
      shown = false;
    });
  }

  String _next(SavedWord w, int g) {
    final copy = SavedWord.fromJson(w.toJson())..review(g);
    final d = copy.due.difference(DateTime.now());
    return d.inHours >= 1 ? '${(d.inHours / 24).round()}d' : '<1m';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (i >= queue.length) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.celebration, size: 72, color: cs.primary),
            const SizedBox(height: 12),
            const Text('Session done. Muito bem!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
          ]),
        ),
      );
    }
    final w = queue[i];
    return Scaffold(
      appBar: AppBar(title: Text('${i + 1} / ${queue.length}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          LinearProgressIndicator(value: i / queue.length),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(children: [
                  Text(w.word, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800)),
                  IconButton(onPressed: () => speak(w.word), icon: const Icon(Icons.volume_up)),
                  const SizedBox(height: 12),
                  Text('"${w.context}"', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
                  if (shown) ...[
                    const Divider(height: 40),
                    if (w.ipa != null) Text(w.ipa!, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16)),
                    const SizedBox(height: 8),
                    Text(w.meaning, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    if (w.note.isNotEmpty) ...[const SizedBox(height: 12), Text('💡 ${w.note}', textAlign: TextAlign.center)],
                  ],
                ]),
              ),
            ),
          ),
          if (!shown)
            SizedBox(width: double.infinity, height: 52, child: FilledButton(onPressed: () => setState(() => shown = true), child: const Text('Show answer')))
          else
            Row(children: [
              for (final (g, label, color) in [(0, 'Again', cs.error), (1, 'Hard', Colors.orange), (2, 'Good', Colors.green), (3, 'Easy', cs.primary)])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: () => _grade(g),
                      child: Column(children: [Text(label), Text(_next(w, g), style: const TextStyle(fontSize: 11))]),
                    ),
                  ),
                ),
            ]),
        ]),
      ),
    );
  }
}

/// Words → a file in any cloud drive (two-way, automatic) and → AnkiDroid.
class SyncPage extends StatefulWidget {
  final Store store;
  const SyncPage({super.key, required this.store});

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  Store get store => widget.store;
  late Future<String> _anki = store.ankiState();
  bool busy = false;

  Future<void> _run(Future<String?> Function() f) async {
    setState(() => busy = true);
    String? msg;
    try {
      msg = await f();
    } catch (e) {
      msg = 'Failed: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (msg != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _sendToAnki() async {
    if (await store.ankiState() == 'permission' && !await store.ankiPermission()) return 'AnkiDroid access was not allowed';
    setState(() {
      _anki = store.ankiState();
    });
    final n = await store.sendToAnki();
    return n == 0 ? 'AnkiDroid already has all your words' : 'Added $n word${n == 1 ? '' : 's'} to the deck "LinguaScroll Português"';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = TextStyle(color: cs.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync words')),
      body: ListenableBuilder(
        listenable: store,
        builder: (_, _) {
          final linked = store.pref('syncUri') != null;
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (busy) const LinearProgressIndicator(),
            const Text('Cloud drive', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Keeps your saved words, notes and review progress in one file in Google Drive, OneDrive, Dropbox, Nextcloud, '
                'Proton Drive, or any drive app on this phone. Changes sync both ways, automatically: after every change and '
                'whenever you come back to the app.', style: muted),
            const SizedBox(height: 8),
            Text('1. Sign in once in your drive\'s own app (install it if needed).\n'
                '2. Tap "Create sync file", open the ☰ menu in the picker and choose that drive.\n'
                '3. On another phone: "Use an existing sync file" and pick the same file.\n'
                'LinguaScroll never sees your password or a sign-in token: Android only lets it open that one file.', style: muted),
            const SizedBox(height: 12),
            if (linked) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_done_outlined),
                title: Text(store.syncName ?? 'Sync file'),
                subtitle: Text(store.pref('syncStatus') ?? 'Not synced yet'),
              ),
              Wrap(spacing: 8, children: [
                FilledButton.icon(onPressed: busy ? null : () => _run(store.syncNow), icon: const Icon(Icons.sync), label: const Text('Sync now')),
                OutlinedButton(onPressed: busy ? null : () => _run(() => store.unlinkCloud().then((_) => 'Unlinked: the file stays in your drive')), child: const Text('Unlink')),
              ]),
            ] else
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: busy ? null : () => _run(() async => await store.linkCloud(create: true) ? store.pref('syncStatus') : null),
                  icon: const Icon(Icons.add_to_drive),
                  label: const Text('Create sync file'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => _run(() async => await store.linkCloud(create: false) ? store.pref('syncStatus') : null),
                  child: const Text('Use an existing sync file'),
                ),
              ]),
            const Divider(height: 40),
            const Text('Anki', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            FutureBuilder<String>(
              future: _anki,
              builder: (_, snap) => switch (snap.data) {
                null => const SizedBox.shrink(),
                'missing' => Text('Install AnkiDroid (free, from Google Play or F-Droid) to send your words straight into Anki; '
                    'AnkiWeb then syncs them to Anki on your computer. Or use Export → Anki (TSV) and import the file in Anki.', style: muted),
                _ => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Adds each saved word as a card (word + sentence → meaning, IPA, note) to the deck "LinguaScroll Português". '
                        'Words already in AnkiDroid are skipped, so send again after saving more.', style: muted),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy || store.words.isEmpty ? null : () => _run(_sendToAnki),
                      icon: const Icon(Icons.style),
                      label: const Text('Send words to AnkiDroid'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Send new words automatically'),
                      subtitle: const Text('A few seconds after you save a word'),
                      value: store.ankiAuto,
                      onChanged: busy
                          ? null
                          : (v) => _run(() async {
                                if (v && await store.ankiState() == 'permission' && !await store.ankiPermission()) return 'AnkiDroid access was not allowed';
                                store.ankiAuto = v;
                                return null;
                              }),
                    ),
                  ]),
              },
            ),
          ]);
        },
      ),
    );
  }
}
