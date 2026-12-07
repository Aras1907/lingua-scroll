import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';

final _tts = FlutterTts();

Future<void> speak(String text) async {
  await _tts.setLanguage('pt-PT');
  await _tts.setSpeechRate(0.42);
  await _tts.speak(text);
}

/// Only fixed, https, well-known learning sites are ever opened (no arbitrary URLs from data).
Future<void> openSite(String url) async {
  final uri = Uri.parse(url);
  assert(uri.scheme == 'https');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// One subtitle line where every word is tappable. Saved words are underlined.
class SubtitleLine extends StatelessWidget {
  final String text;
  final double size;
  final Store store;
  final void Function(String word) onWord;
  final TextAlign align;
  final Color color;
  const SubtitleLine(this.text,
      {super.key, required this.size, required this.store, required this.onWord, this.align = TextAlign.center, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Wrap(
      alignment: align == TextAlign.center ? WrapAlignment.center : WrapAlignment.start,
      children: [
        for (final (t, isWord) in tokenize(text))
          if (!isWord)
            Text(t, style: TextStyle(fontSize: size, color: color, height: 1.35))
          else
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => onWord(t),
              child: Text(
                t,
                style: TextStyle(
                  fontSize: size,
                  height: 1.35,
                  color: store.isSaved(t) ? accent : color,
                  fontWeight: FontWeight.w500,
                  decoration: store.isSaved(t) ? TextDecoration.underline : null,
                  decorationColor: accent,
                ),
              ),
            ),
      ],
    );
  }
}

Future<void> showWordSheet(BuildContext context,
    {required Store store, required String word, required String context_, String? videoId, int atMs = 0, VoidCallback? onReplay}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.35,
      maxChildSize: 0.95,
      builder: (_, scroll) => _WordSheet(store, word, context_, videoId, atMs, onReplay, scroll),
    ),
  );
}

class _WordSheet extends StatefulWidget {
  final Store store;
  final String word, sentence;
  final String? videoId;
  final int atMs;
  final VoidCallback? onReplay;
  final ScrollController scroll;
  const _WordSheet(this.store, this.word, this.sentence, this.videoId, this.atMs, this.onReplay, this.scroll);

  @override
  State<_WordSheet> createState() => _WordSheetState();
}

class _WordSheetState extends State<_WordSheet> {
  Entry? entry, lemmaEntry;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = widget.store.dict;
    var e = d.lookup(widget.word);
    // clitic forms like "dá-me": fall back to the verb part
    if (e == null && widget.word.contains('-')) e = d.lookup(widget.word.split('-').first);
    e ??= await Dictionary.lookupOnline(widget.word);
    final l = e?.lemma;
    if (!mounted) return;
    setState(() {
      entry = e;
      lemmaEntry = l == null ? null : d.lookup(l);
      loading = false;
    });
  }

  String get w => widget.word.toLowerCase();
  String get base => entry?.lemma ?? w;

  void _toggleSave() {
    final s = widget.store;
    if (s.isSaved(w)) {
      s.unsave(w);
    } else {
      final meaning = [
        if (entry != null) entry!.shortMeaning,
        if (lemmaEntry != null) '${entry!.lemma}: ${lemmaEntry!.shortMeaning}',
      ].join(' · ');
      s.save(SavedWord(
        word: w,
        meaning: meaning.isEmpty ? '(no definition found)' : meaning,
        context: widget.sentence,
        lemma: entry?.lemma,
        ipa: entry?.ipa ?? lemmaEntry?.ipa,
        videoId: widget.videoId,
        atMs: widget.atMs,
      ));
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final saved = widget.store.isSaved(w);
    final ipa = entry?.ipa ?? lemmaEntry?.ipa;
    final enc = Uri.encodeComponent(w);
    final encBase = Uri.encodeComponent(base);
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(w, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (ipa != null) Text(ipa, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16)),
            ]),
          ),
          IconButton.filledTonal(tooltip: 'Listen', onPressed: () => speak(w), icon: const Icon(Icons.volume_up)),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _toggleSave,
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_add_outlined),
            label: Text(saved ? 'Saved' : 'Save'),
          ),
        ]),
        const SizedBox(height: 16),
        if (loading)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (entry == null)
          Text('No dictionary entry found. Try the links below.', style: TextStyle(color: cs.onSurfaceVariant))
        else ...[
          if (entry!.lemma != null && entry!.lemma != w)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text.rich(TextSpan(children: [
                const TextSpan(text: 'Form of '),
                TextSpan(text: entry!.lemma, style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
              ])),
            ),
          for (final s in entry!.senses) _senseCard(s, cs),
          if (lemmaEntry != null) ...[
            const SizedBox(height: 8),
            Text('${entry!.lemma}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            for (final s in lemmaEntry!.senses.take(2)) _senseCard(s, cs),
          ],
          if (entry!.online) Text('Source: Wiktionary (online)', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
        ],
        const SizedBox(height: 12),
        _section('In this video'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
          child: Text('"${widget.sentence}"', style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 15)),
        ),
        const SizedBox(height: 16),
        _section('Ways to learn it'),
        Text('Methods polyglots use. Pick the ones that fit you.', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 8),
        _method(Icons.bookmark_add, 'Sentence mining + spaced repetition',
            'Save it with this sentence, then review it in the Words tab just before you forget it.', _toggleSave, saved ? 'Saved' : 'Save'),
        if (widget.onReplay != null)
          _method(Icons.record_voice_over, 'Shadowing', 'Replay the line and say it out loud with the speaker, copying the rhythm.', () {
            Navigator.pop(context);
            widget.onReplay!();
          }, 'Replay line'),
        _method(Icons.hearing, 'Hear native speakers', 'Compare several Portuguese (Portugal) pronunciations.',
            () => openSite('https://forvo.com/word/$enc/#pt'), 'Forvo'),
        _method(Icons.menu_book, 'Monolingual definition', 'Read the Portuguese definition from a dictionary made in Portugal.',
            () => openSite('https://dicionario.priberam.org/$encBase'), 'Priberam'),
        _method(Icons.library_books, 'Second dictionary', 'Porto Editora dictionary with European Portuguese usage.',
            () => openSite('https://www.infopedia.pt/dicionarios/lingua-portuguesa/$encBase'), 'Infopédia'),
        _method(Icons.format_quote, 'Lots of real examples', 'See the word in many translated sentences.',
            () => openSite('https://context.reverso.net/translation/portuguese-english/$enc'), 'Reverso'),
        if (entry?.isVerb == true || lemmaEntry?.isVerb == true)
          _method(Icons.table_chart, 'Conjugation table', 'European Portuguese conjugation, all tenses.',
              () => openSite('https://www.conjuga-me.net/verbo-$encBase'), 'Conjuga-me'),
        _method(Icons.image, 'Picture it', 'Link the word to an image instead of a translation.',
            () => openSite('https://www.google.com/search?tbm=isch&q=$enc'), 'Images'),
        _method(Icons.lightbulb, 'Mnemonic', 'Write your own memory hook. It will appear on your flashcard.', saved ? _editNote : null,
            saved ? 'Add note' : 'Save first'),
      ],
    );
  }

  Future<void> _editNote() async {
    final s = widget.store.saved(w)!;
    final c = TextEditingController(text: s.note);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mnemonic for "$w"'),
        content: TextField(controller: c, autofocus: true, maxLength: 200, decoration: const InputDecoration(hintText: 'e.g. "fixe" sounds like "fix" → cool')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (r != null) {
      s.note = r;
      widget.store.persistWords();
    }
  }

  Widget _section(String t) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)));

  Widget _senseCard(Sense s, ColorScheme cs) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 4, children: [
            if (s.pos.isNotEmpty) _chip(s.pos, cs.primaryContainer, cs.onPrimaryContainer),
            for (final t in s.tags)
              _chip(t == 'Brazil' ? 'Brazil only' : (t == 'Portugal' ? 'Portugal' : t),
                  t == 'Brazil' ? cs.errorContainer : cs.surfaceContainerHighest, t == 'Brazil' ? cs.onErrorContainer : cs.onSurface),
          ]),
          const SizedBox(height: 4),
          for (final (i, g) in s.glosses.indexed) Text('${i + 1}. $g', style: const TextStyle(fontSize: 15, height: 1.35)),
          if (s.example != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('“${s.example![0]}”${s.example![1].isNotEmpty ? '\n   ${s.example![1]}' : ''}',
                  style: TextStyle(color: cs.onSurfaceVariant, fontStyle: FontStyle.italic, fontSize: 13)),
            ),
        ]),
      );

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(t, style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w600)),
      );

  Widget _method(IconData icon, String title, String body, VoidCallback? onTap, String action) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: Icon(icon),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: Text(body, style: const TextStyle(fontSize: 12)),
          trailing: TextButton(onPressed: onTap, child: Text(action)),
        ),
      );
}
