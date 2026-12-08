import 'dart:math';

import 'package:flutter/material.dart';

import 'data.dart';
import 'home.dart';
import 'word_sheet.dart';

/// One word to test: where it came from and what it means.
class QuizWord {
  final String word, meaning, sentence;
  final SavedWord? saved;
  final String? videoId;
  final int atMs;
  const QuizWord(this.word, this.meaning, this.sentence, {this.saved, this.videoId, this.atMs = 0});
}

class QuizQuestion {
  final QuizWord w;
  final bool cloze; // true: pick the missing word in the sentence; false: pick the meaning
  final List<String> options;
  const QuizQuestion(this.w, this.cloze, this.options);
  String get answer => cloze ? w.word : w.meaning;
}

String _short(String m) => m.split(' · ').last.replaceAll(RegExp(r'\s*\([^)]*\)'), '').split(';').first.trim();

/// A short English meaning for a quiz option: European senses first, inflections resolved to their lemma.
String? quizMeaning(Dictionary d, String word) {
  Sense? pick(String w) => d.lookup(w)?.senses.where((s) => s.glosses.isNotEmpty && !s.tags.contains('Brazil')).firstOrNull;
  final s = pick(word);
  if (s == null) return null;
  final g = s.lemma != null && s.lemma != word ? pick(s.lemma!)?.glosses.first : s.glosses.first;
  if (g == null) return null;
  final m = _short(g);
  return m.isEmpty || m.length > 60 ? null : m;
}

/// The sentence with [word] blanked out, or null if the word isn't in it.
String? blank(String sentence, String word) {
  for (final (t, isWord) in tokenize(sentence)) {
    if (isWord && t.toLowerCase() == word) return sentence.replaceFirst(RegExp('(?<![\\p{L}-])${RegExp.escape(t)}(?![\\p{L}-])', unicode: true), '_____');
  }
  return null;
}

/// Up to [n] questions, alternating "what does it mean" and "which word fits"; 3 wrong options from the other words.
List<QuizQuestion> buildQuiz(List<QuizWord> pool, Random r, {int n = 10}) {
  final words = {for (final w in pool) w.word: w}.values.toList()..shuffle(r);
  if (words.length < 4) return const [];
  final out = <QuizQuestion>[];
  for (final w in words.take(n).toList()) {
    final cloze = out.length.isOdd && blank(w.sentence, w.word) != null;
    String key(QuizWord x) => cloze ? x.word : x.meaning;
    final wrong = {for (final o in [...words]..shuffle(r)) if (key(o) != key(w)) key(o)}.take(3);
    out.add(QuizQuestion(w, cloze, [key(w), ...wrong]..shuffle(r)));
  }
  return out;
}

List<QuizWord> savedQuizWords(Store s) => [
      for (final w in s.words)
        if (quizMeaning(s.dict, w.word) ?? _short(w.meaning) case final m when m.isNotEmpty && !m.startsWith('(no definition'))
          QuizWord(w.word, m, w.context, saved: w, videoId: w.videoId, atMs: w.atMs),
    ];

/// Words from the subtitles of [ids] that aren't saved yet and have a dictionary meaning.
Future<List<QuizWord>> contentQuizWords(Store s, List<String> ids) async {
  final out = <QuizWord>[];
  for (final id in ids) {
    final List<Cue> cues;
    try {
      cues = await s.subtitles(id);
    } catch (_) {
      continue; // online captions can fail; the other videos still count
    }
    for (final c in cues) {
      for (final (t, isWord) in tokenize(c.text)) {
        final w = t.toLowerCase();
        if (!isWord || w.length < 4 || s.isSaved(w)) continue;
        if (quizMeaning(s.dict, w) case final m?) out.add(QuizWord(w, m, c.text, videoId: id, atMs: c.start));
      }
    }
  }
  return out;
}

/// Recently watched videos, or the top recommendations if nothing was watched yet.
List<String> quizVideoIds(Store s) {
  final h = s.history.where((id) => s.byId(id) != null).take(8).toList();
  return h.isNotEmpty ? h : s.recommended().take(5).map((v) => v.id).toList();
}

Future<void> openQuiz(BuildContext context, Store store, String title, Future<List<QuizWord>> pool) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPage(store: store, title: title, pool: pool)));

class QuizPage extends StatefulWidget {
  final Store store;
  final String title;
  final Future<List<QuizWord>> pool;
  const QuizPage({super.key, required this.store, required this.title, required this.pool});

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  late final Future<List<QuizQuestion>> _qs = widget.pool.then((p) => buildQuiz(p, Random()));
  int i = 0;
  String? picked;
  final missed = <QuizWord>[];

  void _pick(QuizQuestion q, String o) {
    if (picked != null) return;
    setState(() => picked = o);
    if (o == q.answer) return;
    missed.add(q.w);
    if (q.w.saved case final w?) {
      w.review(0); // a miss sends the word back into spaced-repetition review
      widget.store.persistWords();
    }
  }

  void _save(QuizWord w) => widget.store.save(SavedWord(word: w.word, meaning: w.meaning, context: w.sentence, videoId: w.videoId, atMs: w.atMs));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: FutureBuilder<List<QuizQuestion>>(
          future: _qs,
          builder: (_, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final qs = snap.data!;
            if (qs.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Not enough words for a test yet. Save at least 4 words, or watch a video with subtitles first.', textAlign: TextAlign.center),
                ),
              );
            }
            return i >= qs.length ? _done(qs.length) : _question(qs, qs[i]);
          },
        ),
      );

  Widget _question(List<QuizQuestion> qs, QuizQuestion q) {
    final cs = Theme.of(context).colorScheme;
    final w = q.w;
    return ListView(padding: const EdgeInsets.all(20), children: [
      LinearProgressIndicator(value: i / qs.length),
      const SizedBox(height: 24),
      if (q.cloze) ...[
        Text('Which word fits?', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Text(picked == null ? blank(w.sentence, w.word)! : w.sentence, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
      ] else ...[
        Text('What does it mean?', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Row(children: [
          Flexible(child: Text(w.word, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800))),
          IconButton(tooltip: 'Listen', onPressed: () => speak(w.word), icon: const Icon(Icons.volume_up)),
        ]),
        Text('"${w.sentence}"', style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
      ],
      const SizedBox(height: 24),
      for (final o in q.options)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              alignment: Alignment.centerLeft,
              backgroundColor: picked == null
                  ? null
                  : o == q.answer
                      ? Colors.green.withValues(alpha: 0.25)
                      : o == picked
                          ? cs.error.withValues(alpha: 0.25)
                          : null,
            ),
            onPressed: () => _pick(q, o),
            child: Text(o, style: const TextStyle(fontSize: 17)),
          ),
        ),
      if (picked != null) ...[
        const SizedBox(height: 8),
        Text(picked == q.answer ? 'Certo! ✓' : 'Not quite: ${w.word} = ${w.meaning}',
            style: TextStyle(fontWeight: FontWeight.w700, color: picked == q.answer ? Colors.green : cs.error)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: () => setState(() => (i++, picked = null)), child: Text(i + 1 < qs.length ? 'Next' : 'See score')),
          if (w.saved == null)
            ListenableBuilder(
              listenable: widget.store,
              builder: (_, _) => widget.store.isSaved(w.word)
                  ? const OutlinedButton(onPressed: null, child: Text('Saved'))
                  : OutlinedButton.icon(onPressed: () => _save(w), icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save word')),
            ),
          if (w.videoId != null && widget.store.byId(w.videoId!) != null)
            TextButton.icon(
              onPressed: () => openVideo(context, widget.store, widget.store.byId(w.videoId!)!, startMs: w.atMs),
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Hear it in the video'),
            ),
        ]),
      ],
    ]);
  }

  Widget _done(int n) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Icon(missed.isEmpty ? Icons.emoji_events : Icons.school, size: 72, color: cs.primary),
      const SizedBox(height: 12),
      Text('${n - missed.length} / $n correct', textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      if (missed.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(missed.any((w) => w.saved != null) ? 'Missed saved words are back in your review queue.' : 'Words to practise:',
            textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
        for (final w in missed)
          ListTile(
            title: Text(w.word, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(w.meaning),
            trailing: w.saved != null
                ? null
                : ListenableBuilder(
                    listenable: widget.store,
                    builder: (_, _) => IconButton(
                      tooltip: 'Save word',
                      icon: Icon(widget.store.isSaved(w.word) ? Icons.bookmark : Icons.bookmark_add_outlined),
                      onPressed: widget.store.isSaved(w.word) ? null : () => _save(w),
                    ),
                  ),
          ),
      ],
      const SizedBox(height: 16),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ]);
  }
}
