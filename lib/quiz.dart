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

// ---- typed flashcards: see the English, type the Portuguese (hints); Portuguese → English is check-only ----

enum Verdict { correct, accent, typo, missingWord, synonym, wrong }

/// Lowercase, no punctuation, no leading article.
String normAnswer(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s-]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceFirst(RegExp(r'^(o|a|os|as|um|uma) '), '');

int _lev(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      cur[j] = min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length];
}

/// Checks a typed Portuguese answer: exact, right but for accents, a small typo (1 letter up to 6 letters, 2 above),
/// one word missing from a longer answer, or another word with the same meaning ([synonyms], accepted too).
({Verdict verdict, String answer}) checkTyped(String typed, List<String> answers, {List<String> synonyms = const []}) {
  final t = normAnswer(typed);
  if (t.isEmpty || answers.isEmpty) return (verdict: Verdict.wrong, answer: answers.firstOrNull ?? '');
  final norm = [for (final a in answers) normAnswer(a)];
  for (var i = 0; i < answers.length; i++) {
    if (norm[i] == t) return (verdict: Verdict.correct, answer: answers[i]);
  }
  for (var i = 0; i < answers.length; i++) {
    if (fold(norm[i]) == fold(t)) return (verdict: Verdict.accent, answer: answers[i]);
  }
  for (final s in synonyms) {
    if (fold(normAnswer(s)) == fold(t)) return (verdict: Verdict.synonym, answer: s);
  }
  final ft = fold(t);
  for (var i = 0; i < answers.length; i++) {
    final n = fold(norm[i]);
    final allowed = n.length <= 3 ? 0 : n.length <= 6 ? 1 : 2;
    if (_lev(n, ft) <= allowed) return (verdict: Verdict.typo, answer: answers[i]);
    final aw = n.split(' '), tw = ft.split(' ');
    if (aw.length >= 2 && tw.length == aw.length - 1 && tw.every((w) => aw.any((x) => _lev(x, w) <= (x.length > 4 ? 1 : 0)))) {
      return (verdict: Verdict.missingWord, answer: answers[i]);
    }
  }
  return (verdict: Verdict.wrong, answer: answers.first);
}

/// Hint: keep what's typed up to the first wrong letter, put the right letter there and drop the rest; if all of it
/// is right, add the next letter. Aims at the accepted answer closest to what was typed (missing accents aren't wrong).
String hintFor(String typed, List<String> answers) {
  int ok(String a) {
    var i = 0;
    while (i < typed.length && i < a.length && fold(typed[i]) == fold(a[i])) {
      i++;
    }
    return i;
  }

  final a = answers.map((a) => a.trim()).reduce((x, y) => ok(y) > ok(x) ? y : x);
  return a.substring(0, min(a.length, ok(a) + 1));
}

final _grammar = RegExp(r'\b(of|person|singular|plural|feminine|masculine|indicative|subjunctive|participle|imperative|gerund|inflection|form|tense)\b');

/// English meanings of a saved word: the dictionary meaning, then the saved meaning split into its parts.
List<String> englishAnswers(SavedWord w, Dictionary d) {
  final out = <String>[];
  void add(String s) {
    s = s.replaceAll(RegExp(r'\([^)]*\)|"[^"]*"'), '').trim();
    if (s.isNotEmpty && s.length <= 40 && !_grammar.hasMatch(s) && !out.contains(s)) out.add(s);
  }

  quizMeaning(d, w.word)?.split(RegExp(r'[,;/]')).forEach(add);
  for (final part in w.meaning.split(' · ')) {
    part.replaceFirst(RegExp(r'^[^:]{1,30}: '), '').split(RegExp(r'[,;/]')).forEach(add);
  }
  return out;
}

/// The word as saved, its dictionary form, and the user's own alternatives. Hints aim at these.
List<String> portugueseAnswers(SavedWord w) => {w.word, if (w.lemma != null) w.lemma!, ...w.altPt}.toList();

/// Other Portuguese words with one of the card's English meanings: accepted, with a note naming the word from the video.
List<String> synonymsFor(SavedWord w, Dictionary d) {
  final own = portugueseAnswers(w).map(fold).toSet();
  return {for (final e in englishAnswers(w, d)) ...d.wordsMeaning(e)}.where((s) => !own.contains(fold(s))).toList();
}

class TypeQuizPage extends StatefulWidget {
  final Store store;
  const TypeQuizPage({super.key, required this.store});

  @override
  State<TypeQuizPage> createState() => _TypeQuizPageState();
}

class _TypeQuizPageState extends State<TypeQuizPage> {
  Store get store => widget.store;
  /// false (default): see the English, type the Portuguese. true: see the Portuguese, think of the English, check.
  bool toEnglish = false;
  late List<SavedWord> queue = _queue();
  int i = 0, hints = 0, right = 0;
  final input = TextEditingController();
  final focus = FocusNode();
  ({Verdict verdict, String answer})? result;
  bool revealed = false, checked = false;

  /// Due words first; only words with an English meaning to show or check.
  List<SavedWord> _queue() {
    final due = store.due.toSet();
    final ok = store.words.where((w) => englishAnswers(w, store.dict).isNotEmpty).toList()..shuffle();
    return (ok..sort((a, b) => (due.contains(b) ? 1 : 0) - (due.contains(a) ? 1 : 0))).take(20).toList();
  }

  SavedWord get w => queue[i];

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void _flip() => setState(() {
        toEnglish = !toEnglish;
        queue = _queue();
        i = right = 0;
        _reset();
      });

  void _reset() {
    hints = 0;
    result = null;
    revealed = checked = false;
    input.clear();
    // the field was disabled while showing the result; give the keyboard back for the next card
    if (!toEnglish) WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  void _next() => setState(() {
        i++;
        _reset();
      });

  void _hint() {
    final answers = portugueseAnswers(w);
    final h = hintFor(input.text, answers);
    hints++;
    input.value = TextEditingValue(text: h, selection: TextSelection.collapsed(offset: h.length));
    if (answers.any((a) => normAnswer(a) == normAnswer(h))) return _finish(revealed: true);
    setState(() {});
  }

  void _check() => input.text.trim().isEmpty ? _hint() : _finish();

  void _finish({bool revealed = false}) {
    final r = revealed
        ? (verdict: Verdict.wrong, answer: w.word)
        : checkTyped(input.text, portugueseAnswers(w), synonyms: synonymsFor(w, store.dict));
    setState(() {
      result = r;
      this.revealed = revealed;
    });
    _grade(r.verdict != Verdict.wrong, clean: hints == 0 && const {Verdict.correct, Verdict.accent, Verdict.synonym}.contains(r.verdict));
  }

  /// Spaced repetition: a miss sends the word back to review; a right answer counts only when the word was due.
  void _grade(bool good, {required bool clean}) {
    if (good) right++;
    if (!good) {
      w.review(0);
    } else if (!w.due.isAfter(DateTime.now())) {
      w.review(clean ? 2 : 1);
    }
    store.persistWords();
  }

  void _addAlt(String a) {
    a = a.trim();
    if (a.isEmpty || portugueseAnswers(w).any((x) => normAnswer(x) == normAnswer(a))) return;
    w.altPt.add(a);
    store.persistWords();
  }

  /// "My answer was right too": accept it from now on and count this card as right.
  void _acceptMine() {
    _addAlt(input.text);
    setState(() {
      right++;
      result = (verdict: Verdict.correct, answer: input.text.trim());
    });
  }

  Future<void> _addAltDialog() async {
    final c = TextEditingController();
    final a = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Also accept for "${w.word}"'),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Add')),
        ],
      ),
    );
    if (a != null) setState(() => _addAlt(a));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flashcards'),
        actions: [
          TextButton.icon(onPressed: _flip, icon: const Icon(Icons.swap_horiz), label: Text(toEnglish ? 'PT → EN' : 'EN → PT')),
        ],
      ),
      body: queue.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Save some words first.', textAlign: TextAlign.center)))
          : i >= queue.length
              ? _done(cs)
              : ListView(padding: const EdgeInsets.all(20), children: [
                  LinearProgressIndicator(value: i / queue.length),
                  const SizedBox(height: 24),
                  ...(toEnglish ? _checkCard(cs) : _typeCard(cs)),
                ]),
    );
  }

  Widget _done(ColorScheme cs) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.emoji_events, size: 72, color: cs.primary),
          const SizedBox(height: 12),
          Text('$right / ${queue.length} right', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ]),
      );

  /// Portuguese → English: no typing; think of the meaning, check, and say whether you knew it.
  List<Widget> _checkCard(ColorScheme cs) => [
        Text('What does it mean in English?', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        Row(children: [
          Flexible(child: Text(w.word, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800))),
          IconButton(tooltip: 'Listen', onPressed: () => speak(w.word), icon: const Icon(Icons.volume_up)),
        ]),
        Text('"${w.context}"', style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
        const SizedBox(height: 24),
        if (!checked)
          FilledButton(onPressed: () => setState(() => checked = true), child: const Text('Check'))
        else ...[
          Text(englishAnswers(w, store.dict).join(' · '), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          if (w.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('💡 ${w.note}')),
          const SizedBox(height: 20),
          Wrap(spacing: 8, children: [
            FilledButton(
              onPressed: () {
                _grade(true, clean: true);
                _next();
              },
              child: const Text('I knew it'),
            ),
            OutlinedButton(
              onPressed: () {
                _grade(false, clean: false);
                _next();
              },
              child: const Text('Not yet'),
            ),
          ]),
        ],
      ];

  /// English → Portuguese: type the word, with letter-by-letter hints.
  List<Widget> _typeCard(ColorScheme cs) {
    final r = result;
    final gap = blank(w.context, w.word);
    final answers = portugueseAnswers(w);
    return [
      Text('Type it in Portuguese', style: TextStyle(color: cs.onSurfaceVariant)),
      const SizedBox(height: 8),
      Text(englishAnswers(w, store.dict).first, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
      if (gap != null) Text('"$gap"', style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
      const SizedBox(height: 20),
      TextField(
        controller: input,
        focusNode: focus,
        autofocus: true,
        enabled: r == null,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _check(),
        decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'em português'),
      ),
      const SizedBox(height: 12),
      if (r == null)
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: _check, child: const Text('Check')),
          OutlinedButton.icon(onPressed: _hint, icon: const Icon(Icons.lightbulb_outline), label: Text(hints == 0 ? 'Hint' : 'More hint')),
          TextButton(
            onPressed: () {
              input.text = w.word;
              _finish(revealed: true);
            },
            child: const Text('Show answer'),
          ),
        ])
      else ...[
        Text(
          switch (r.verdict) {
            Verdict.correct => 'Certo! ✓${hints > 0 ? ' (with $hints hint${hints == 1 ? '' : 's'})' : ''}',
            Verdict.accent => 'Right, mind the accents: ${r.answer}',
            Verdict.synonym => 'Also right ✓ In the video: "${w.word}"',
            Verdict.typo => 'Almost: small typo. It\'s "${r.answer}"',
            Verdict.missingWord => 'Almost: a word is missing. It\'s "${r.answer}"',
            Verdict.wrong => 'Answer: ${w.word}',
          },
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: r.verdict == Verdict.wrong
                ? cs.error
                : const {Verdict.correct, Verdict.synonym}.contains(r.verdict)
                    ? Colors.green
                    : Colors.orange,
          ),
        ),
        if (gap != null) Text('"${w.context}"', style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Text('Accepted answers', style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in answers)
            w.altPt.contains(a)
                ? InputChip(
                    label: Text(a),
                    onDeleted: () {
                      w.altPt.remove(a);
                      store.persistWords();
                      setState(() {});
                    },
                  )
                : Chip(label: Text(a)),
          ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Add alternative'), onPressed: _addAltDialog),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: _next, child: Text(i + 1 < queue.length ? 'Next' : 'See score')),
          if (r.verdict == Verdict.wrong && !revealed && input.text.trim().isNotEmpty)
            OutlinedButton(onPressed: _acceptMine, child: Text('"${input.text.trim()}" is right too')),
        ]),
      ],
    ];
  }
}
