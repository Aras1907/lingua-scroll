import 'package:flutter_test/flutter_test.dart';
import 'package:lingua_scroll/data.dart';
import 'package:lingua_scroll/live.dart';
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
  });
}
