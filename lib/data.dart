import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'online.dart';

/// Languages the app can be set up for. Only those with a bundled catalog are enabled.
const languages = [
  ('pt-PT', 'Português (Portugal)', 'European Portuguese', '🇵🇹', true),
  ('es-ES', 'Español (España)', 'Spanish', '🇪🇸', false),
  ('fr-FR', 'Français', 'French', '🇫🇷', false),
  ('de-DE', 'Deutsch', 'German', '🇩🇪', false),
  ('it-IT', 'Italiano', 'Italian', '🇮🇹', false),
];

class Video {
  final String id, title, channel, captions, date;
  final String? src, user; // src 'tiktok' (user = @handle); null = YouTube
  final String? cid, thumbUrl; // YouTube channel id; thumbUrl only for online videos
  final int duration, words, wpm, views;
  final bool short;
  final List<String> topics;

  Video.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        title = j['title'],
        channel = j['channel'],
        captions = j['captions'],
        date = j['date'] ?? '',
        duration = j['duration'],
        words = j['words'],
        wpm = j['wpm'],
        views = j['views'] ?? 0,
        short = j['short'],
        topics = List<String>.from(j['topics']),
        src = j['src'],
        user = j['user'],
        cid = j['cid'],
        thumbUrl = null;

  /// A video fetched at runtime from a creator the user follows (not in the bundled catalog).
  /// Subtitles come from YouTube's caption tracks when it has any (see Online.captions); TikToks have none.
  Video.online({required this.id, required this.title, required this.channel, this.cid, this.user, this.thumbUrl, this.duration = 0, this.short = false, bool tiktok = false})
      : captions = 'online',
        date = '',
        words = 0,
        wpm = 0,
        views = 0,
        topics = const ['YouTube · live subtitles'],
        src = tiktok ? 'tiktok' : null;

  /// Creator key: YouTube channel id, or the TikTok handle (`tt:handle`). Old catalogs without cid fall back to the name.
  String get creatorId => tiktok ? 'tt:$user' : (cid ?? 'name:$channel');
  bool get online => captions == 'online';

  /// Subtitles from speech recognition (Whisper or YouTube's) rather than written by a person.
  bool get auto => captions == 'auto' || online;
  bool get tiktok => src == 'tiktok';

  String get thumb => 'https://i.ytimg.com/vi/$id/${short ? 'oar2' : 'hqdefault'}.jpg';
  String get thumbFallback => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  /// Speech rate as a rough difficulty signal for learners.
  String get level => wpm == 0 ? 'Online' : wpm < 120 ? 'Easy' : (wpm < 160 ? 'Medium' : 'Fast');

  String get length {
    final m = duration ~/ 60, s = duration % 60;
    return m >= 60 ? '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// A creator the user can follow: a YouTube channel (id = channel id) or a TikTok account (id = `tt:handle`).
class Creator {
  final String id, name;
  final String? logo;
  const Creator(this.id, this.name, [this.logo]);
  bool get tiktok => id.startsWith('tt:');
  String get handle => id.substring(3);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'logo': logo};
  factory Creator.fromJson(Map<String, dynamic> j) => Creator(j['id'], j['name'], j['logo']);
}

/// A Shorts-feed item: a real short, or a 25-60 s segment of a captioned video (endMs 0 = to the end).
class Clip {
  final Video video;
  final int startMs, endMs;
  final String hook;
  const Clip(this.video, this.startMs, this.endMs, this.hook);
  String get key => '${video.id}@$startMs';
}

class Cue {
  final int start, end;
  final String text;
  final List<int>? _offsets; // each word's start, ms after [start], from the catalog
  Cue(this.start, this.end, this.text, [this._offsets]);

  /// Absolute start of each tappable word (same order as the words of [tokenize]).
  /// Lines without measured timing are spread over the line by word length.
  late final List<int> wordStarts = () {
    final words = [for (final (t, w) in tokenize(text)) if (w) t];
    if (_offsets case final o? when o.length == words.length) return visibleStarts([for (final x in o) start + x], start, end);
    final total = words.fold(0, (n, w) => n + w.length + 1);
    final out = <int>[];
    var acc = 0;
    for (final w in words) {
      out.add(start + ((end - start) * acc / max(total, 1)).round());
      acc += w.length + 1;
    }
    return out;
  }();

  /// Index (among the words) of the word being spoken at [ms], or -1 outside the line.
  int wordAt(int ms) {
    if (ms < start || ms >= end) return -1;
    var i = -1;
    for (final s in wordStarts) {
      if (s > ms) break;
      i++;
    }
    return i;
  }
}

/// Measured word starts can share a time or be a few ms apart (fast speech, ASR rounding): such words were never
/// highlighted. Keeps the order and gives every word at least ~140 ms (less only when the line is too short).
List<int> visibleStarts(List<int> s, int start, int end) {
  final n = s.length, gap = min(140, (end - start) ~/ (n + 1));
  final out = [...s];
  for (var i = 0; i < n; i++) {
    out[i] = max(out[i], i == 0 ? start : out[i - 1] + gap);
  }
  for (var i = n - 1; i >= 0; i--) {
    out[i] = min(out[i], (i == n - 1 ? end : out[i + 1]) - gap);
  }
  return out;
}

final _token = RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ]+(?:-[A-Za-zÀ-ÖØ-öø-ÿ]+)*");

/// Splits a subtitle line into tappable words and the text between them.
List<(String, bool)> tokenize(String line) {
  final out = <(String, bool)>[];
  var last = 0;
  for (final m in _token.allMatches(line)) {
    if (m.start > last) out.add((line.substring(last, m.start), false));
    out.add((m.group(0)!, true));
    last = m.end;
  }
  if (last < line.length) out.add((line.substring(last), false));
  return out;
}

class Sense {
  final String pos;
  final List<String> glosses;
  final String? lemma;
  final List<String> tags;
  final List<String>? example;
  Sense(this.pos, this.glosses, this.lemma, this.tags, this.example);
}

class Entry {
  final String word;
  final String? ipa;
  final List<Sense> senses;
  final bool online;
  Entry(this.word, this.ipa, this.senses, {this.online = false});

  String? get lemma => senses.map((s) => s.lemma).firstWhere((l) => l != null, orElse: () => null);
  bool get isVerb => senses.any((s) => s.pos == 'verb');
  String get shortMeaning => senses.isEmpty ? '' : senses.first.glosses.first;
}

class Dictionary {
  final Map<String, dynamic> _data;
  Dictionary(this._data);

  Entry? lookup(String raw) {
    final w = raw.toLowerCase();
    final d = _data[w];
    if (d == null) return null;
    return Entry(
      w,
      d['i'],
      [
        for (final e in d['e'] as List)
          Sense(e['p'], List<String>.from(e['g']), e['l'], List<String>.from(e['t'] ?? const []),
              e['x'] == null ? null : List<String>.from(e['x'])),
      ],
    );
  }

  /// English gloss → Portuguese words with that meaning (European senses only), main meanings first, built on first use.
  late final Map<String, List<String>> _byGloss = () {
    final rank = <String, Map<String, int>>{};
    _data.forEach((w, d) {
      final senses = d['e'] as List;
      for (var si = 0; si < senses.length; si++) {
        final e = senses[si];
        if ((e['t'] as List?)?.contains('Brazil') == true) continue;
        final gs = (e['g'] as List).take(2).toList();
        for (var gi = 0; gi < gs.length; gi++) {
          final g = gs[gi] as String;
          if (e['l'] != null && g.contains(' of ')) continue; // "plural of casa": a word form, not a meaning
          final parts = g.replaceAll(RegExp(r'\([^)]*\)'), '').split(RegExp('[,;]'));
          for (var pi = 0; pi < parts.length; pi++) {
            final k = glossKey(parts[pi]);
            if (k.isEmpty || k.length > 30) continue;
            final m = rank[k] ??= {};
            m[w] = min(m[w] ?? 99, si * 4 + gi * 2 + pi);
          }
        }
      }
    });
    return {for (final e in rank.entries) e.key: e.value.keys.toList()..sort((a, b) => e.value[a]!.compareTo(e.value[b]!))};
  }();

  static String glossKey(String s) => s.trim().toLowerCase().replaceFirst(RegExp(r'^(to|a|an|the) '), '');

  /// Portuguese words meaning [english], e.g. "pretty" → bonito, lindo. Tries simple English stems ("cooking" → cook).
  List<String> wordsMeaning(String english) {
    final w = glossKey(english);
    for (final k in [
      w,
      if (w.endsWith('ing') && w.length > 5) ...[w.substring(0, w.length - 3), '${w.substring(0, w.length - 3)}e'],
      if (w.endsWith('ies')) '${w.substring(0, w.length - 3)}y',
      if (w.endsWith('s') && w.length > 3) w.substring(0, w.length - 1),
    ]) {
      if (_byGloss[k] case final r? when r.isNotEmpty) return r;
    }
    return const [];
  }

  /// An English search in Portuguese ("football news" → "futebol notícia"); words that are Portuguese already, or have
  /// no translation, stay as typed. Null when nothing changes.
  String? toPortuguese(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || _portuguese(q)) return null;
    // the hand-picked topic words first (the dictionary ranks "news" → nova next to notícias), with their accents
    String? pt(String w) {
      final picks = _synonyms[fold(w)]?.split('|'), found = wordsMeaning(w);
      if (picks == null) return found.firstOrNull;
      return found.where((f) => picks.contains(fold(f))).firstOrNull ?? picks.first;
    }

    final out = pt(q) ??
        [
          for (final w in q.split(RegExp(r'\s+')))
            if (!_stop.contains(w)) _portuguese(w) || w.length < 3 ? w : (pt(w) ?? w),
        ].join(' ');
    return out == q || out.isEmpty ? null : out;
  }

  /// A Portuguese headword, not just an English loan listed as "alternative spelling of futebol".
  bool _portuguese(String w) {
    final g = ((_data[w]?['e'] as List?)?.firstOrNull?['g'] as List?)?.firstOrNull;
    return g is String && !g.startsWith('alternative ');
  }

  static const _stop = {'the', 'a', 'an', 'of', 'and', 'for', 'in', 'on', 'with', 'my', 'about', 'videos', 'video'};

  /// Wiktionary REST fallback for words not in the bundled dictionary (names, rare words).
  static Future<Entry?> lookupOnline(String word) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.https('en.wiktionary.org', '/api/rest_v1/page/definition/${Uri.encodeComponent(word.toLowerCase())}');
      final res = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final pt = body['pt'] as List?;
      if (pt == null || pt.isEmpty) return null;
      String strip(String s) => s.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll('&nbsp;', ' ').trim();
      return Entry(word, null, [
        for (final p in pt.take(4))
          Sense(
            (p['partOfSpeech'] ?? '').toString().toLowerCase(),
            [for (final d in (p['definitions'] as List).take(4)) strip(d['definition'] ?? '')]..removeWhere((g) => g.isEmpty),
            null,
            const [],
            null,
          ),
      ]..removeWhere((s) => s.glosses.isEmpty), online: true);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

class SavedWord {
  final String word;
  String meaning, context, note;
  final String? lemma, ipa, videoId;
  final int atMs;
  final DateTime added;
  // Pronunciation: the word's own section of the clip (ms in the video). clip0 = as detected, clip = after the
  // user's adjustment. voice = path of the user's own recording, which replaces the clip when set.
  final (int, int)? clip0;
  (int, int)? clip;
  String? voice;
  /// Portuguese words the user also accepts when typing this card (their own synonyms).
  final List<String> altPt;
  // SM-2 style spaced repetition state
  DateTime due;
  double ease;
  int interval, reps;

  SavedWord({
    required this.word,
    required this.meaning,
    required this.context,
    this.note = '',
    this.lemma,
    this.ipa,
    this.videoId,
    this.atMs = 0,
    this.clip0,
    this.clip,
    this.voice,
    List<String>? altPt,
    DateTime? added,
    DateTime? due,
    this.ease = 2.5,
    this.interval = 0,
    this.reps = 0,
  })  : altPt = altPt ?? [],
        added = added ?? DateTime.now(),
        due = due ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'word': word, 'meaning': meaning, 'context': context, 'note': note, 'lemma': lemma, 'ipa': ipa,
        'videoId': videoId, 'atMs': atMs, 'added': added.toIso8601String(), 'due': due.toIso8601String(),
        'ease': ease, 'interval': interval, 'reps': reps,
        if (clip0 case (final a, final b)) 'clip0': [a, b],
        if (clip case (final a, final b)) 'clip': [a, b],
        'voice': voice,
        if (altPt.isNotEmpty) 'altPt': altPt,
      };

  static (int, int)? _range(Object? v) => v is List && v.length == 2 && v[0] is int && v[1] is int ? (v[0] as int, v[1] as int) : null;

  factory SavedWord.fromJson(Map<String, dynamic> j) => SavedWord(
        word: j['word'], meaning: j['meaning'] ?? '', context: j['context'] ?? '', note: j['note'] ?? '',
        lemma: j['lemma'], ipa: j['ipa'], videoId: j['videoId'], atMs: j['atMs'] ?? 0,
        added: DateTime.tryParse(j['added'] ?? ''), due: DateTime.tryParse(j['due'] ?? ''),
        ease: (j['ease'] ?? 2.5).toDouble(), interval: j['interval'] ?? 0, reps: j['reps'] ?? 0,
        clip0: _range(j['clip0']), clip: _range(j['clip']), voice: j['voice'],
        altPt: _strings(j['altPt']),
      );

  static List<String> _strings(Object? v) => v is List ? [for (final x in v) if (x is String && x.trim().isNotEmpty) x.trim()] : [];

  /// grade: 0 = again, 1 = hard, 2 = good, 3 = easy
  void review(int grade, [DateTime? now]) {
    now ??= DateTime.now();
    if (grade == 0) {
      reps = 0;
      interval = 0;
      ease = (ease - 0.2).clamp(1.3, 3.0);
      due = now.add(const Duration(minutes: 1));
      return;
    }
    reps++;
    ease = (ease + [0, -0.15, 0, 0.15][grade]).clamp(1.3, 3.0);
    interval = reps == 1 ? (grade == 3 ? 3 : 1) : (reps == 2 ? 3 : (interval * ease * (grade == 1 ? 0.6 : 1)).round());
    due = now.add(Duration(days: interval.clamp(1, 3650)));
  }
}

/// All persistent user state. One ChangeNotifier keeps the UI in sync without extra packages.
class Store extends ChangeNotifier {
  final SharedPreferences _p;
  final List<Video> _videos;
  final Dictionary dict;
  final Map<String, List<Cue>> _subs = {};

  final List<Clip> _clips;

  /// Catalog filtered by the "auto subtitles" setting.
  List<Video> get videos => showAuto ? _videos : _videos.where((v) => !v.auto).toList();
  List<Clip> get clips => showAuto ? _clips : _clips.where((c) => !c.video.auto).toList();

  Store._(this._p, this._videos, this.dict, this._clips) {
    words = [
      for (final s in _p.getStringList('words') ?? const []) SavedWord.fromJson(jsonDecode(s)),
    ];
  }

  static Future<Store> load() async {
    final catalog = jsonDecode(await rootBundle.loadString('assets/catalog.json'));
    final dict = await compute(jsonDecode, await rootBundle.loadString('assets/dict.json'));
    final videos = [for (final v in catalog['videos']) Video.fromJson(v)];
    final byId = {for (final v in videos) v.id: v};
    return Store._(
      await SharedPreferences.getInstance(),
      videos,
      Dictionary(dict as Map<String, dynamic>),
      [
        for (final v in videos.where((v) => v.short)) Clip(v, 0, 0, v.title),
        for (final c in catalog['clips'] ?? const [])
          if (byId[c['v']] case final v?) Clip(v, c['s'], c['e'], c['hook']),
      ],
    );
  }

  late List<SavedWord> words;

  String? get language => _p.getString('language');
  set language(String? v) => _set(() => v == null ? _p.remove('language') : _p.setString('language', v));

  List<String> get interests => _p.getStringList('interests') ?? const [];
  set interests(List<String> v) => _set(() => _p.setStringList('interests', v));

  /// Interests in the user's own words ("futebol, cozinha, gaming"), matched against titles, channels and topics.
  String get interestText => _p.getString('interestText') ?? '';
  set interestText(String v) => _set(() => _p.setString('interestText', v.trim()));

  /// The user's own interests: any genre or keyword ("memes", "anime", "Benfica"), kept comma-separated in [interestText].
  List<String> get customInterests => [for (final s in interestText.split(',')) if (s.trim().isNotEmpty) s.trim()];
  set customInterests(List<String> v) => interestText = v.join(', ');

  bool get recommend => _p.getBool('recommend') ?? true;
  set recommend(bool v) => _set(() => _p.setBool('recommend', v));

  double get subtitleSize => _p.getDouble('subtitleSize') ?? 20;
  set subtitleSize(double v) => _set(() => _p.setDouble('subtitleSize', v));

  /// Also show videos whose subtitles come from YouTube's speech recognition (may contain mistakes).
  bool get showAuto => _p.getBool('showAuto') ?? true;
  set showAuto(bool v) => _set(() => _p.setBool('showAuto', v));

  /// Highlight each word as it is spoken.
  bool get karaoke => _p.getBool('karaoke') ?? true;
  set karaoke(bool v) => _set(() => _p.setBool('karaoke', v));

  bool get onboarded => _p.getBool('onboarded') ?? false;
  set onboarded(bool v) => _set(() => _p.setBool('onboarded', v));

  /// Most recent first.
  List<String> get history => _p.getStringList('history') ?? const [];
  void watched(String id) => _set(() => _p.setStringList('history', [id, ...history.where((h) => h != id)].take(300).toList()));
  void clearHistory() => _set(() => _p.remove('history'));

  void _set(void Function() f) {
    f();
    notifyListeners();
  }

  List<String> get topics => ({for (final v in videos) ...v.topics}.toList()..sort());
  Video? byId(String id) => _videos.where((v) => v.id == id).firstOrNull ?? online[id];

  /// Live YouTube videos found for each of the user's interests by the background sync (discover.dart).
  late final Map<String, List<Video>> interestVideos = () {
    final out = {
      for (final e in (jsonDecode(_p.getString('interestVideos') ?? '{}') as Map).entries)
        e.key as String: [
          for (final m in e.value as List) Video.online(id: m['id'], title: m['title'], channel: m['channel'], cid: m['cid'], duration: m['duration'] ?? 0),
        ],
    };
    for (final v in out.values.expand((l) => l)) {
      online.putIfAbsent(v.id, () => v); // playable, and found by byId (history)
    }
    return out;
  }();

  void setInterestVideos(Map<String, List<Video>> found) => _set(() {
        interestVideos
          ..clear()
          ..addAll(found);
        for (final v in found.values.expand((l) => l)) {
          online.putIfAbsent(v.id, () => v);
        }
        _p.setString('interestVideos', jsonEncode({
          for (final e in found.entries)
            e.key: [for (final v in e.value) {'id': v.id, 'title': v.title, 'channel': v.channel, 'cid': v.cid, 'duration': v.duration}],
        }));
      });

  // ---- creators & subscriptions ----
  /// Videos fetched from followed creators this session, by id (so history/words can find them).
  final Map<String, Video> online = {};

  /// Every creator in the bundled catalog, most videos first.
  late final List<Creator> catalogCreators = () {
    final n = <String, int>{}, names = <String, String>{};
    for (final v in _videos) {
      n[v.creatorId] = (n[v.creatorId] ?? 0) + 1;
      names[v.creatorId] = v.tiktok ? '@${v.user}' : v.channel;
    }
    return [for (final id in n.keys.toList()..sort((a, b) => n[b]!.compareTo(n[a]!))) Creator(id, names[id]!)];
  }();

  List<Creator> get subscriptions => [for (final s in _p.getStringList('subs') ?? const []) Creator.fromJson(jsonDecode(s))];
  bool isSubscribed(String creatorId) => subscriptions.any((c) => c.id == creatorId);
  void subscribe(Creator c) => _setSubs([c, ...subscriptions.where((s) => s.id != c.id)]);
  void unsubscribe(String creatorId) => _setSubs(subscriptions.where((s) => s.id != creatorId).toList());
  /// European Portuguese verdicts for YouTube channels found online (`PtSearch.isPt`), kept between sessions.
  /// v2: stated country + speech (v1 verdicts were speech only and are checked again).
  late final Map<String, bool> ptChannels = {
    for (final e in (jsonDecode(_p.getString('ptChannels2') ?? '{}') as Map).entries) e.key as String: e.value == true,
  };
  void setPtChannel(String cid, bool ok) {
    ptChannels[cid] = ok;
    _p.setString('ptChannels2', jsonEncode(ptChannels));
  }

  void _setSubs(List<Creator> l) => _set(() => _p.setStringList('subs', [for (final c in l) jsonEncode(c.toJson())]));
  Creator creatorOf(Video v) => Creator(v.creatorId, v.tiktok ? '@${v.user}' : v.channel);

  Future<List<Cue>> subtitles(String id) async {
    if (_subs[id] case final c?) return c;
    if (online[id] case final v?) return _subs[id] = v.tiktok ? const [] : await Online.captions(id);
    final raw = jsonDecode(await rootBundle.loadString('assets/subs/$id.json')) as List;
    return _subs[id] = [for (final c in raw) Cue(c[0], c[1], c[2], c.length > 3 ? List<int>.from(c[3]) : null)];
  }

  // ---- saved words ----
  SavedWord? saved(String w) => words.where((s) => s.word == w.toLowerCase()).firstOrNull;
  bool isSaved(String w) => saved(w) != null;

  void save(SavedWord w) {
    words = [w, ...words.where((s) => s.word != w.word)];
    if (deletedWords.remove(w.word) != null) _p.setString('deletedWords', jsonEncode(deletedWords));
    _persistWords();
  }

  /// [keepVoice]: the caller deletes the recording itself later (e.g. after an undo window).
  void unsave(String w, {bool keepVoice = false}) {
    if (saved(w)?.voice case final v? when !keepVoice) File(v).delete().ignore(); // the recording goes with the word
    words = words.where((s) => s.word != w.toLowerCase()).toList();
    // tombstone, so cloud sync removes it on the other devices too
    _p.setString('deletedWords', jsonEncode(deletedWords..[w.toLowerCase()] = DateTime.now().toUtc().toIso8601String()));
    _persistWords();
  }

  void persistWords() => _persistWords();
  void _persistWords() => _set(() {
        wordsVersion++;
        _p.setStringList('words', [for (final w in words) jsonEncode(w.toJson())]);
      });

  // ---- cloud sync (sync.dart) ----
  /// Bumped on every change to the saved words; auto-sync watches it.
  int wordsVersion = 0;
  late final Map<String, String> deletedWords = Map<String, String>.from(jsonDecode(_p.getString('deletedWords') ?? '{}'));
  String? pref(String k) => _p.getString(k);
  void setPref(String k, String? v) => _set(() => v == null ? _p.remove(k) : _p.setString(k, v));
  void applySynced(List<SavedWord> l, Map<String, String> deleted) {
    words = l;
    deletedWords
      ..clear()
      ..addAll(deleted);
    _p.setString('deletedWords', jsonEncode(deletedWords));
    _persistWords();
  }

  List<SavedWord> get due => words.where((w) => !w.due.isAfter(DateTime.now())).toList();

  // ---- recommendations ----
  /// Score = declared interests + topics/channels of recently watched videos. Unwatched first.
  List<Video> recommended({bool shorts = false}) {
    final score = _scorer();
    final ids = <String>{};
    final pool = [
      ...videos.where((v) => v.short == shorts),
      if (!shorts && showAuto) ...interestVideos.values.expand((l) => l), // live YouTube finds (auto subtitles)
    ].where((v) => ids.add(v.id)).toList()
      ..sort((a, b) => score(b).compareTo(score(a)));
    // take turns between the user's choices (10 each), so a big topic doesn't bury a small interest
    final seen = history.toSet();
    final buckets = [
      for (final t in interests) [for (final v in pool) if (v.topics.contains(t)) v],
      for (final c in customInterests)
        () {
          final w = interestWords(c, dict), live = {for (final v in interestVideos[c] ?? const <Video>[]) v.id};
          return [for (final v in pool) if (live.contains(v.id) || w.hasMatch(fold('${v.title} ${v.channel} ${v.topics.join(' ')}'))) v];
        }(),
    ].map((b) => b.where((v) => !seen.contains(v.id)).take(10).toList()).toList();
    final out = <Video>[], used = <String>{};
    for (var r = 0; r < 10; r++) {
      for (final b in buckets) {
        if (r < b.length && used.add(b[r].id)) out.add(b[r]);
      }
    }
    return diversify([...out, ...pool.where((v) => !used.contains(v.id))]);
  }

  /// Shorts feed: clips ranked by their video's score, never two clips of one video in a row.
  List<Clip> shortsFeed() {
    final watchedClips = (_p.getStringList('clipsSeen') ?? const []).toSet();
    final score = recommend ? _scorer() : (Video _) => 0.0;
    final rnd = Random();
    final ranked = [...clips]
      ..shuffle(rnd)
      ..sort((a, b) => (score(b.video) - (watchedClips.contains(b.key) ? 50 : 0)).compareTo(score(a.video) - (watchedClips.contains(a.key) ? 50 : 0)));
    // real Shorts are rare (few have captions): show one, then three clips, so they aren't buried;
    // those slots take turns between TikTok and YouTube Shorts, so TikToks are never ranked out of sight
    final tiktoks = ranked.where((c) => c.video.tiktok).toList(), real = ranked.where((c) => c.video.short && !c.video.tiktok).toList();
    ranked.removeWhere((c) => c.video.short || c.video.tiktok);
    final out = <Clip>[];
    var turn = 0;
    while (ranked.isNotEmpty || real.isNotEmpty || tiktoks.isNotEmpty) {
      if ((real.isNotEmpty || tiktoks.isNotEmpty) && out.length % 4 == 0) {
        final tt = tiktoks.isNotEmpty && ((turn++).isEven || real.isEmpty);
        out.add((tt ? tiktoks : real).removeAt(0));
        continue;
      }
      if (ranked.isEmpty) {
        out.addAll([...real, ...tiktoks]);
        break;
      }
      final i = ranked.indexWhere((c) => out.isEmpty || c.video.id != out.last.video.id);
      out.add(ranked.removeAt(i < 0 ? 0 : i));
    }
    return out;
  }

  void clipSeen(Clip c) => _p.setStringList('clipsSeen', [c.key, ...(_p.getStringList('clipsSeen') ?? const []).where((k) => k != c.key)].take(2000).toList());

  /// What the user chose comes first: declared topics and own interests (+5 each) always outweigh what was
  /// watched lately (scaled to at most +2), which used to swamp them through labels every video shares.
  double Function(Video) _scorer() {
    const sourceLabels = {'Creators', 'YouTube · live subtitles'}; // where a video comes from, not what it's about
    final hist = history.take(40).map(byId).whereType<Video>().toList();
    final histW = <String, double>{}, chanW = <String, double>{};
    for (final (i, v) in hist.indexed) {
      final w = 1 / (1 + i * 0.15); // recent views count more
      for (final t in v.topics.where((t) => !sourceLabels.contains(t))) {
        histW[t] = (histW[t] ?? 0) + w;
      }
      chanW[v.channel] = (chanW[v.channel] ?? 0) + w;
    }
    final maxT = histW.values.fold(0.0, max), maxC = chanW.values.fold(0.0, max);
    final topicW = {for (final e in histW.entries) e.key: e.value * 2 / max(maxT, 2)};
    for (final t in interests) {
      topicW[t] = (topicW[t] ?? 0) + 5;
    }
    final seen = history.toSet();
    final subs = {for (final c in subscriptions) c.id};
    final words = interestWords(interestText, dict);
    final found = {for (final l in interestVideos.values) for (final v in l) v.id}; // live finds for the interests
    return (Video v) =>
        v.topics.fold(0.0, (a, t) => a + (topicW[t] ?? 0)) +
        (chanW[v.channel] ?? 0) * 1.5 / max(maxC, 1.5) +
        (subs.contains(v.creatorId) ? 3 : 0) +
        (interestText.isNotEmpty && words.hasMatch(fold('${v.title} ${v.channel} ${v.topics.join(' ')}')) || found.contains(v.id) ? 5 : 0) -
        (seen.contains(v.id) ? 100 : 0);
  }

  List<Video> related(Video v) {
    double score(Video o) =>
        o.topics.where(v.topics.contains).length * 2 + (o.channel == v.channel ? 1 : 0) - (history.contains(o.id) ? 1.5 : 0);
    return videos.where((o) => o.id != v.id && !o.short).toList()..sort((a, b) => score(b).compareTo(score(a)));
  }
}

/// Reorders a ranked list so one channel never fills the screen: each pick skips channels used in the last
/// [gap] picks while another candidate is close by (keeps the ranking otherwise).
List<Video> diversify(List<Video> ranked, {int gap = 6}) {
  final rest = [...ranked], out = <Video>[];
  while (rest.isNotEmpty) {
    final recent = {for (final v in out.skip(out.length > gap ? out.length - gap : 0)) v.channel};
    final i = rest.take(40).toList().indexWhere((v) => !recent.contains(v.channel));
    out.add(rest.removeAt(i < 0 ? 0 : i));
  }
  return out;
}

String fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áàâã]'), 'a')
    .replaceAll(RegExp('[éê]'), 'e')
    .replaceAll('í', 'i')
    .replaceAll(RegExp('[óôõ]'), 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

/// English interest words → the Portuguese a video title would use.
const _synonyms = {
  'football': 'futebol', 'soccer': 'futebol', 'cooking': 'cozinha|receita', 'food': 'comida|receita|cozinha', 'travel': 'viagem|viajar',
  'music': 'musica|cancao', 'gaming': 'gaming|jogo|gameplay|minecraft|fortnite|gta', 'games': 'jogo|gaming', 'comedy': 'humor|comedia|piada',
  'funny': 'humor|engracad', 'history': 'historia', 'news': 'noticias', 'politics': 'politica', 'science': 'ciencia', 'tech': 'tecnologia',
  'technology': 'tecnologia', 'cars': 'carro', 'fashion': 'moda', 'makeup': 'maquilhagem', 'beauty': 'beleza|maquilhagem', 'fitness': 'treino|ginasio',
  'sport': 'desporto', 'sports': 'desporto', 'kids': 'criancas|desenhos|infantil', 'cartoons': 'desenhos|animacao', 'money': 'dinheiro|financas|investir',
  'business': 'negocio|empresa', 'books': 'livro', 'movies': 'filme|cinema', 'series': 'serie', 'nature': 'natureza', 'animals': 'animais|animal',
  'religion': 'fe|igreja|deus', 'health': 'saude', 'psychology': 'psicologia', 'love': 'amor', 'family': 'familia', 'house': 'casa', 'home': 'casa',
  'memes': 'meme|humor|piada|engracad', 'meme': 'meme|humor|piada', 'anime': 'anime', 'react': 'reage|reacao|react',
  'pranks': 'partida|apanhados', 'challenge': 'desafio', 'tiktok': 'tiktok|shorts', 'rap': 'rap|hip hop',
  'beach': 'praia', 'friend': 'amigo', 'friends': 'amigos', 'horror': 'terror',
  'streamer': 'stream|live|twitch', 'streaming': 'stream|live|twitch', 'podcast': 'podcast|conversa|entrevista', 'vlog': 'vlog|dia',
};

/// Portuguese words for the same idea as an interest: known synonyms, then the dictionary's words whose
/// meaning is that English word ("cooking" → cozinha, receita, cozinhar). Folded (no accents).
List<String> relatedTerms(String interest, [Dictionary? dict]) {
  final out = <String>{};
  for (final w in fold(interest).split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 3)) {
    out.addAll(_synonyms[w]?.split('|') ?? const []);
    out.addAll((dict?.wordsMeaning(w) ?? const []).take(3).map(fold));
  }
  return (out..removeAll(fold(interest).split(RegExp(r'[^a-z0-9]+')))).where((w) => w.length >= 3).toList();
}

/// One regex for the user's free-text interests and similar ideas; never matches when empty.
RegExp interestWords(String text, [Dictionary? dict]) {
  final words = <String>{
    for (final w in fold(text).split(RegExp(r'[^a-z0-9]+')))
      if (w.length >= 3) ...[w, ...relatedTerms(w, dict)],
  };
  // from the start of a word ("receita" finds "receitas"); short ones whole ("rap" isn't "rapariga")
  final parts = [for (final w in words) w.length < 4 ? '\\b${RegExp.escape(w)}\\b' : '\\b${RegExp.escape(w)}'];
  return parts.isEmpty ? RegExp(r'(?!)') : RegExp(parts.join('|'));
}

// ---- export ----
enum ExportFormat {
  anki('Anki (TSV)', 'tsv'),
  csv('CSV (Excel / Sheets)', 'csv'),
  json('JSON (backup)', 'json'),
  markdown('Markdown', 'md'),
  text('Plain text', 'txt');

  final String label, ext;
  const ExportFormat(this.label, this.ext);
}

String exportWords(List<SavedWord> words, ExportFormat f) {
  // leading = + - @ would run as a formula in Excel/Sheets (CSV injection)
  String csv(String s) => '"${RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'" : ''}${s.replaceAll('"', '""')}"';
  String tsv(String s) => s.replaceAll(RegExp(r'[\t\r\n]+'), ' ');
  switch (f) {
    case ExportFormat.anki:
      // Anki: File > Import, separator Tab, field 1 = front, field 2 = back, field 3 = tags
      return [
        '#separator:tab',
        '#html:false',
        '#tags column:3',
        for (final w in words)
          [tsv(w.word), tsv('${w.meaning}${w.ipa != null ? ' [${w.ipa}]' : ''} — "${w.context}"${w.note.isNotEmpty ? ' (${w.note})' : ''}'), 'pt-PT lingua_scroll'].join('\t'),
      ].join('\n');
    case ExportFormat.csv:
      return [
        'word,lemma,ipa,meaning,context,note,video,added',
        for (final w in words)
          [w.word, w.lemma ?? '', w.ipa ?? '', w.meaning, w.context, w.note, w.videoId == null ? '' : 'https://youtu.be/${w.videoId}?t=${w.atMs ~/ 1000}', w.added.toIso8601String()]
              .map(csv)
              .join(','),
      ].join('\n');
    case ExportFormat.json:
      return const JsonEncoder.withIndent('  ').convert([for (final w in words) w.toJson()]);
    case ExportFormat.markdown:
      return [
        '# My Portuguese words',
        '',
        '| Word | Meaning | Context |',
        '|---|---|---|',
        for (final w in words) '| **${w.word}** ${w.ipa ?? ''} | ${w.meaning.replaceAll('|', '/')} | ${w.context.replaceAll('|', '/')} |',
      ].join('\n');
    case ExportFormat.text:
      return [for (final w in words) '${w.word} — ${w.meaning}\n   "${w.context}"'].join('\n\n');
  }
}
