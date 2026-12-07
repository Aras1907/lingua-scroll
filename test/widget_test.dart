import 'package:flutter_test/flutter_test.dart';
import 'package:lingua_scroll/data.dart';
import 'package:lingua_scroll/watch.dart';

void main() {
  test('cueAt finds the line on screen, -1 between lines', () {
    const cues = [Cue(0, 1000, 'a'), Cue(1000, 2500, 'b'), Cue(4000, 5000, 'c')];
    expect(cueAt(cues, 0), 0);
    expect(cueAt(cues, 999), 0);
    expect(cueAt(cues, 1000), 1);
    expect(cueAt(cues, 3000), -1);
    expect(cueAt(cues, 4500), 2);
    expect(cueAt(cues, 9000), -1);
    expect(cueAt(const [], 10), -1);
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
}
