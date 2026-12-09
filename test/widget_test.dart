import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lingua_scroll/data.dart';
import 'dart:math';

import 'package:lingua_scroll/live.dart';
import 'package:lingua_scroll/online.dart';
import 'package:lingua_scroll/quiz.dart';
import 'package:lingua_scroll/sync.dart';
import 'package:lingua_scroll/watch.dart';

void main() {
  test('cueAt finds the line on screen, -1 between lines', () {
    final cues = [Cue(0, 1000, 'a'), Cue(1000, 2500, 'b'), Cue(4000, 5000, 'c')];
    expect(cueAt(cues, 0), 0);
    expect(cueAt(cues, 999), 0);
    expect(cueAt(cues, 1000), 1);
    expect(cueAt(cues, 3000), -1);
    expect(cueAt(cues, 4500), 2);
    expect(cueAt(cues, 9000), -1);
    expect(cueAt(const [], 10), -1);
  });

  test('wordAt uses measured word timing, else spreads words over the line', () {
    final timed = Cue(1000, 3000, 'Olá, dá-me o pão!', [0, 400, 900, 1200]);
    expect(timed.wordStarts, [1000, 1400, 1900, 2200]);
    expect(timed.wordAt(999), -1);
    expect(timed.wordAt(1000), 0);
    expect(timed.wordAt(1950), 2);
    expect(timed.wordAt(2999), 3);
    expect(timed.wordAt(3000), -1);
    final est = Cue(0, 1000, 'um dois', [5]); // offsets don't match the words: ignored
    expect(est.wordStarts, [0, 375]);
  });

  test('wordClip cuts one word with a margin; saved words keep clip and recording', () {
    final c = Cue(1000, 3000, 'Olá, dá-me o pão!', [0, 400, 900, 1200]);
    expect(wordClip(c, 1), (1250, 2050)); // dá-me: 1400..1900 ± 150
    expect(wordClip(c, 3), (2050, 3150)); // last word runs to the line end
    expect(wordClip(c, 9), isNull);
    final w = SavedWord(word: 'dá-me', meaning: '', context: '', clip0: (1250, 2050), clip: (1350, 2050), voice: '/x/w1.m4a');
    final r = SavedWord.fromJson(w.toJson());
    expect((r.clip0, r.clip, r.voice), ((1250, 2050), (1350, 2050), '/x/w1.m4a'));
    expect(SavedWord.fromJson({'word': 'a'}).clip, isNull); // words saved by older versions
  });

  test('tokenize keeps punctuation and Portuguese words with accents and clitics', () {
    final t = tokenize('Olá, dá-me o pão!');
    expect([for (final (s, w) in t) if (w) s], ['Olá', 'dá-me', 'o', 'pão']);
    expect(t.map((e) => e.$1).join(), 'Olá, dá-me o pão!');
  });

  test('spaced repetition grows intervals and resets on Again', () {
    final now = DateTime(2026, 1, 1);
    final w = SavedWord(word: 'fixe', meaning: 'cool', context: 'É fixe.');
    w.review(2, now);
    expect(w.interval, 1);
    w.review(2, now);
    expect(w.interval, 3);
    w.review(2, now);
    expect(w.interval, greaterThan(3));
    w.review(0, now);
    expect(w.interval, 0);
    expect(w.reps, 0);
    expect(w.due.isBefore(now.add(const Duration(hours: 1))), isTrue);
  });

  test('exports escape separators', () {
    final w = SavedWord(word: 'casa', meaning: 'house, "home"', context: 'A minha\tcasa');
    expect(exportWords([w], ExportFormat.csv), contains('"house, ""home"""'));
    final anki = exportWords([w], ExportFormat.anki).split('\n').last.split('\t');
    expect(anki.length, 3); // tab inside the context must not add a column
    expect(SavedWord.fromJson(w.toJson()).meaning, w.meaning);
    final evil = SavedWord(word: 'x', meaning: '=HYPERLINK("http://evil")', context: '');
    expect(exportWords([evil], ExportFormat.csv), contains('"\'=HYPERLINK'));
  });

  test('creators: ids per platform, JSON round-trip', () {
    final yt = Video.online(id: 'abc', title: 't', channel: 'Windoh', cid: 'UCjlL3AqX17cYfq0tfN4ygMQ');
    final tt = Video.online(id: '7448728913473309984', title: 't', channel: '@ric', user: 'ric', tiktok: true, short: true);
    expect(yt.creatorId, 'UCjlL3AqX17cYfq0tfN4ygMQ');
    expect(tt.creatorId, 'tt:ric');
    expect(tt.tiktok && tt.auto && tt.online, isTrue);
    final c = Creator.fromJson(Creator('tt:ric', '@ric', 'https://x/y.jpg').toJson());
    expect((c.tiktok, c.handle, c.logo), (true, 'ric', 'https://x/y.jpg'));
  });

  test('live captions merge: growing lines replace, new lines append', () {
    final l = <String>[];
    expect(merge(l, ['bom dia']), isTrue);
    expect(merge(l, ['bom dia a todos']), isTrue);
    expect(merge(l, ['bom dia a todos', 'hoje']), isTrue);
    expect(merge(l, ['bom dia a todos', 'hoje']), isFalse);
    expect(l, ['bom dia a todos', 'hoje']);
  });

  test('free-text interests match Portuguese titles, accents folded', () {
    expect(interestWords('Football, cooking').hasMatch(fold('Receitas fáceis de bacalhau')), isTrue);
    expect(interestWords('football').hasMatch(fold('Benfica vs Porto: análise do jogo de futebol')), isTrue);
    expect(interestWords('').hasMatch('anything'), isFalse);
    expect(interestWords('anime').hasMatch(fold('Autocaravana em La Manga')), isFalse);
    expect(interestWords('rap').hasMatch(fold('uma rapariga gira')), isFalse);
    expect(interestWords('rap').hasMatch(fold('Rap tuga: entrevista')), isTrue);
    expect(interestWords('memes').hasMatch(fold('Os melhores memes tugas')), isTrue);
  });
  test('cloud sync merge: later review wins, deletions spread, remote file paths are never trusted', () {
    final t0 = DateTime.utc(2026, 1, 1);
    SavedWord w(String word, DateTime due, {String? voice}) => SavedWord(word: word, meaning: 'm', context: 'c', added: t0, due: due, voice: voice);
    final local = [w('casa', t0, voice: '/mine.m4a'), w('gato', t0)];
    final remote = [w('casa', t0.add(const Duration(days: 3)), voice: '/data/evil'), w('cão', t0), w('gato', t0)];
    final m = mergeWords(local, {}, remote, {'gato': t0.add(const Duration(hours: 1)).toIso8601String()});
    expect(m.words.map((x) => x.word).toSet(), {'casa', 'cão'});
    final casa = m.words.firstWhere((x) => x.word == 'casa');
    expect(casa.due, t0.add(const Duration(days: 3)));
    expect(casa.voice, '/mine.m4a');
    expect(m.deleted.keys, ['gato']);
    // a word saved again after it was deleted comes back
    final again = SavedWord(word: 'gato', meaning: 'm', context: 'c', added: t0.add(const Duration(days: 1)));
    expect(mergeWords([again], m.deleted, [], {}).words.single.word, 'gato');

    expect(parseSyncFile('').words, isEmpty);
    expect(parseSyncFile('[{"word":"olá","voice":"/x"}]').words.single.voice, isNull); // a plain JSON export works too
    expect(() => parseSyncFile('{"hello":1}'), throwsFormatException);
  });

  test('quiz: 4 distinct options with the answer, cloze blanks whole words only', () {
    expect(blank('A casa é casada.', 'casa'), 'A _____ é casada.');
    expect(blank('Olá', 'casa'), isNull);
    final pool = [for (final (w, m) in [('casa', 'house'), ('gato', 'cat'), ('cão', 'dog'), ('mesa', 'table'), ('pão', 'bread')]) QuizWord(w, m, 'Vejo o $w aqui.')];
    final qs = buildQuiz(pool, Random(1));
    expect(qs.length, 5);
    for (final q in qs) {
      expect(q.options.toSet().length, 4);
      expect(q.options, contains(q.answer));
    }
    expect(qs.where((q) => q.cloze), isNotEmpty);
    expect(buildQuiz(pool.take(3).toList(), Random(1)), isEmpty);
  });

  test('typed answers: hints fix the first wrong letter, typos, missing words and synonyms are caught', () {
    // first wrong letter corrected, the rest dropped; all right so far → one more letter
    expect(hintFor('ba', ['bom']), 'bo'); // the "a" becomes "o", nothing after it
    expect(hintFor('cxyz', ['casa']), 'ca');
    expect(hintFor('cas', ['casa']), 'casa');
    expect(hintFor('', ['casa']), 'c');
    expect(hintFor('li', ['bonito', 'lindo']), 'lin'); // aims at the closest accepted answer
    expect(hintFor('esta', ['está']), 'está'); // missing accents aren't "wrong"; the hint shows them

    Verdict v(String t, List<String> a, [List<String> syn = const []]) => checkTyped(t, a, synonyms: syn).verdict;
    expect(v('Casa!', ['casa']), Verdict.correct);
    expect(v('a casa', ['casa']), Verdict.correct);
    expect(v('esta', ['está']), Verdict.accent);
    expect(v('obrigdo', ['obrigado']), Verdict.typo);
    expect(v('gato', ['pato']), Verdict.typo);
    expect(v('mau', ['bom']), Verdict.wrong);
    expect(v('mar', ['mal']), Verdict.wrong); // short words need the exact spelling
    expect(v('bom dia', ['bom dia amigo']), Verdict.missingWord);
    expect(v('lindo', ['bonito'], ['lindo', 'giro']), Verdict.synonym);
    expect(v('', ['casa']), Verdict.wrong);

    final w = SavedWord(
        word: 'falou', meaning: 'third-person singular preterite indicative of falar; "he spoke" · falar: to speak, talk', context: '', lemma: 'falar', altPt: ['disse']);
    expect(englishAnswers(w, Dictionary({})), ['to speak', 'talk']);
    expect(portugueseAnswers(w), ['falou', 'falar', 'disse']);
    expect(SavedWord.fromJson(w.toJson()).altPt, ['disse']);
    final d = Dictionary({
      'conversar': {'e': [{'p': 'verb', 'g': ['to talk, chat']}]},
      'falei': {'e': [{'p': 'verb', 'g': ['first-person of falar'], 'l': 'falar'}]},
      'papear': {'e': [{'p': 'verb', 'g': ['to talk'], 't': ['Brazil']}]},
    });
    expect(synonymsFor(w, d), ['conversar']); // no inflected forms, no Brazil-only words
  });

  test('European Portuguese speech check', () {
    final (pt, br) = PtSearch.dialect('olá malta hoje estou a fazer um vídeo bué fixe tu vais gostar');
    expect(PtSearch.verdict(pt, br), true);
    final (p2, b2) = PtSearch.dialect('fala galera hoje eu tô fazendo um vídeo né muito bacana');
    expect(PtSearch.verdict(p2, b2), false);
    expect(PtSearch.verdict(0, 1), null); // English or silent: unknown, not remembered
    // the channel's stated country counts too
    expect(PtSearch.regionVerdict('Brasil', pt, br), false);
    expect(PtSearch.regionVerdict('Portugal', 0, 0), true); // little speech, but says Portugal
    expect(PtSearch.regionVerdict('Portugal', p2, b2), false); // a Brazilian creator living in Lisbon
    expect(PtSearch.regionVerdict('', pt, br), true);
    expect(PtSearch.regionVerdict(null, 0, 0), null);
  });

  test('every word gets time to be highlighted', () {
    // two words at the same time and a last word at the very end of the line
    final c = Cue(1000, 3000, 'Tem batata não é', [0, 300, 300, 1990]);
    final ws = c.wordStarts;
    for (var i = 0; i < ws.length; i++) {
      expect(c.wordAt(ws[i]), i);
      expect((i + 1 < ws.length ? ws[i + 1] : c.end) - ws[i], greaterThanOrEqualTo(140));
    }
    expect(ws.first, 1000);
    expect(visibleStarts([0, 0, 0], 0, 100), [0, 25, 50]); // short line: smaller gap, still in order
  });

  test('interests reach similar ideas', () {
    expect(relatedTerms('cooking'), containsAll(['cozinha', 'receita']));
    expect(relatedTerms('Benfica'), isEmpty);
    expect(interestWords('memes').hasMatch('o melhor humor tuga'), true);
  });

  test('For you puts the chosen interests first, even after watching other things', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final cat = jsonDecode(File('assets/catalog.json').readAsStringSync());
    final comedy = [for (final v in cat['videos']) if ((v['topics'] as List).contains('Comedy') && !(v['topics'] as List).contains('Football')) v['id'] as String];
    SharedPreferences.setMockInitialValues({
      'interests': ['Football'],
      'interestText': 'anime',
      'history': comedy.take(30).toList(), // lots of comedy watched lately
    });
    final store = await Store.load();
    final top = store.recommended().take(10).toList();
    final ok = top.where((v) => v.topics.contains('Football') || interestWords('anime', store.dict).hasMatch(fold(v.title))).length;
    expect(ok, greaterThanOrEqualTo(8), reason: top.map((v) => '${v.title} ${v.topics}').join('\n'));
  });

  test('English searches become Portuguese', () {
    final d = Dictionary(jsonDecode(File('assets/dict.json').readAsStringSync()));
    expect(d.toPortuguese('football'), 'futebol');
    expect(d.toPortuguese('cat videos'), 'gato');
    expect(d.toPortuguese('cooking')?.startsWith('cozinh'), true);
    expect(d.toPortuguese('futebol'), isNull); // already Portuguese
    expect(d.toPortuguese('Benfica'), isNull);
  });

  test('Shorts mix TikToks in, and sync files cannot carry odd video ids', () async {
    SharedPreferences.setMockInitialValues({'interests': ['Football']});
    final feed = (await Store.load()).shortsFeed();
    expect(feed.take(16).where((c) => c.video.tiktok).length, greaterThanOrEqualTo(2));
    final w = parseSyncFile('[{"word":"olá","videoId":"x\\" onerror=1","note":"${'a' * 5000}"},{"word":"sim","videoId":"dQw4w9WgXcQ"}]').words;
    expect(w.first.videoId, isNull);
    expect(w.first.note.length, 4000);
    expect(w.last.videoId, 'dQw4w9WgXcQ');
  });
}
