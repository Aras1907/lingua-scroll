import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import 'data.dart';

/// Live lookups for creators the user follows, with no API key and nothing paid:
/// YouTube through youtube_explode_dart (search, channel uploads, caption tracks) and TikTok through its
/// official creator embed page (`/embed/@handle`, latest ~10 videos). Every call can fail (offline, site
/// changes): callers get an empty result or an error message, never a crash.
class Online {
  static final _yt = yte.YoutubeExplode();
  static final _handle = RegExp(r'^[A-Za-z0-9._]{2,24}$');

  /// YouTube channel search, ranked for Portugal.
  static Future<List<Creator>> searchYouTube(String q) => PtSearch.channels(q);

  /// A pasted link or handle: youtube.com/@x, youtube.com/channel/UC…, @x, tiktok.com/@x, or "tiktok:x".
  /// Returns null when it isn't one of those.
  static Future<Creator?> resolve(String input) async {
    final s = input.trim();
    final tt = RegExp(r'^(?:https?://)?(?:www\.|m\.)?tiktok\.com/@([^/?#]+)|^tiktok:@?(\S+)$', caseSensitive: false).firstMatch(s);
    if (tt != null) return tiktokCreator(tt.group(1) ?? tt.group(2)!);
    final ch = RegExp(r'(UC[A-Za-z0-9_-]{22})').firstMatch(s);
    if (ch != null && (s.contains('youtube.com') || s == ch.group(1))) {
      final c = await _yt.channels.get(ch.group(1)!);
      return Creator(c.id.value, c.title, c.logoUrl);
    }
    final h = RegExp(r'^(?:https?://)?(?:www\.|m\.)?(?:youtube\.com/)?@([A-Za-z0-9._-]{3,30})/?$').firstMatch(s);
    if (h != null) {
      final c = await _yt.channels.getByHandle('@${h.group(1)}');
      return Creator(c.id.value, c.title, c.logoUrl);
    }
    return null;
  }

  /// Latest uploads of a followed creator as playable videos (registered in [store.online]).
  static Future<List<Video>> latest(Store store, Creator c) async {
    final list = c.tiktok ? (await _tiktok(c.handle)).$2 : await _youtube(c);
    for (final v in list) {
      store.online.putIfAbsent(v.id, () => v);
    }
    return list;
  }

  /// YouTube's own web API (no key, free) with Portugal as the region. null on any failure.
  static Future<Object?> api(String path, Map<String, Object> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.https('www.youtube.com', '/youtubei/v1/$path', {'prettyPrint': 'false'}));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'context': {
          'client': {'clientName': 'WEB', 'clientVersion': '2.20241201.00.00', 'hl': 'pt-PT', 'gl': 'PT'},
        },
        ...body,
      }));
      final res = await req.close().timeout(const Duration(seconds: 12));
      return res.statusCode == 200 ? jsonDecode(await res.transform(utf8.decoder).join()) : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Every map under [o] that has one of [keys], as (key, value).
  /// The country a channel states on its About page ("Portugal", "Brasil"...), '' when it states none, null when
  /// YouTube couldn't be reached.
  static Future<String?> country(String cid) async {
    final page = await api('browse', {'browseId': cid, 'params': 'EgVhYm91dPIGBAoCEgA%3D'});
    // the About panel's token sits in the page header (the tabs below carry others)
    final token = find(page is Map ? page['header'] : null, const ['continuationCommand']).firstOrNull?.$2['token'];
    if (token is! String) return page == null ? null : '';
    final about = find(await api('browse', {'continuation': token}), const ['aboutChannelViewModel']).firstOrNull?.$2;
    return about == null ? null : (about['country'] as String? ?? '');
  }

  static List<(String, Map)> find(Object? o, List<String> keys) {
    final out = <(String, Map)>[];
    void walk(Object? o) {
      if (o is Map) {
        for (final k in keys) {
          if (o[k] is Map) out.add((k, o[k] as Map));
        }
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(o);
    return out;
  }

  static int secs(String s) => s.split(':').fold(0, (a, p) => a * 60 + (int.tryParse(p) ?? 0));

  /// Latest uploads from the channel's Videos tab (youtube_explode's uploads list lost titles and lengths
  /// when YouTube moved to lockupViewModel).
  static Future<List<Video>> _youtube(Creator c) async {
    final r = await api('browse', {'browseId': c.id, 'params': 'EgZ2aWRlb3PyBgQKAjoA'});
    if (r == null) throw const SocketException('YouTube unavailable');
    return [
      for (final (_, v) in find(r, const ['lockupViewModel']).take(20))
        if (v['contentType'] == 'LOCKUP_CONTENT_TYPE_VIDEO' && v['contentId'] is String)
          Video.online(
            id: v['contentId'],
            title: v['metadata']?['lockupMetadataViewModel']?['title']?['content'] as String? ?? '',
            channel: c.name,
            cid: c.id,
            duration: secs([for (final (_, b) in find(v, const ['thumbnailBadgeViewModel'])) b['text']].whereType<String>().firstOrNull ?? ''),
          ),
    ];
  }

  static Future<Creator?> tiktokCreator(String handle) async => (await _tiktok(handle)).$1;

  /// TikTok's public creator embed (the one websites put on their pages) carries the profile and recent videos as JSON.
  static Future<(Creator?, List<Video>)> _tiktok(String handle) async {
    handle = handle.replaceFirst('@', '');
    if (!_handle.hasMatch(handle)) return (null, <Video>[]);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.https('www.tiktok.com', '/embed/@$handle'));
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return (null, <Video>[]);
      final html = await res.transform(utf8.decoder).join();
      final m = RegExp(r'<script id="__FRONTITY_CONNECT_STATE__"[^>]*>(.*?)</script>', dotAll: true).firstMatch(html);
      if (m == null) return (null, <Video>[]);
      Map? data;
      void find(Object? o) {
        if (data != null) return;
        if (o is Map) {
          if (o['userInfo'] is Map && o['videoList'] is List) data = o;
          o.values.forEach(find);
        } else if (o is List) {
          o.forEach(find);
        }
      }

      find(jsonDecode(m.group(1)!));
      final d = data;
      if (d == null) return (null, <Video>[]);
      final u = d['userInfo'] as Map;
      final c = Creator('tt:${u['uniqueId'] ?? handle}', '@${u['uniqueId'] ?? handle}', u['avatarThumbUrl'] as String?);
      return (
        c,
        [
          for (final v in d['videoList'] as List)
            if (v is Map && v['id'] is String && RegExp(r'^\d{5,25}$').hasMatch(v['id']) && v['privateItem'] != true)
              Video.online(
                id: v['id'],
                title: (v['desc'] as String? ?? '').replaceAll(RegExp(r'#\S+'), '').trim(),
                channel: c.name,
                user: c.handle,
                thumbUrl: v['coverUrl'] as String?,
                short: true,
                tiktok: true,
              ),
        ],
      );
    } catch (_) {
      return (null, <Video>[]);
    } finally {
      client.close(force: true);
    }
  }

  /// Caption text without speech-recognition sound tags ("[música]", "[aplausos]").
  static String _tags(String t) => t.replaceAll(RegExp(r'\[[^\]]*\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Portuguese caption track of a YouTube video: written ones first (pt-PT, then pt), else YouTube's speech
  /// recognition. Word times are estimated in the app. Empty when the video has none.
  static Future<List<Cue>> captions(String id) async {
    try {
      final m = await _yt.videos.closedCaptions.getManifest(id).timeout(const Duration(seconds: 15));
      int rank(yte.ClosedCaptionTrackInfo t) {
        final l = t.language.code.toLowerCase();
        final base = l == 'pt-pt' ? 0 : (l == 'pt' ? 1 : (l.startsWith('pt') ? 3 : 9));
        return base + (t.isAutoGenerated ? 1 : 0);
      }

      final tracks = m.tracks.where((t) => rank(t) < 9).toList()..sort((a, b) => rank(a).compareTo(rank(b)));
      if (tracks.isEmpty) return const [];
      final cc = await _yt.videos.closedCaptions.get(tracks.first);
      return [
        for (final c in cc.captions)
          if (_tags(c.text).isNotEmpty)
            Cue(c.offset.inMilliseconds, c.end.inMilliseconds, _tags(c.text), [
              // speech-recognition tracks time every word; Cue ignores these when they don't match its words
              if (c.parts.length > 1)
                for (final p in c.parts)
                  for (final (_, w) in tokenize(_tags(p.text)))
                    if (w) p.offset.inMilliseconds,
            ]),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// Search all of YouTube but keep only European Portuguese speakers. YouTube's results for Portuguese are mostly
/// Brazilian, so every channel is checked once from what is actually said in one of its videos (YouTube's speech
/// captions), with the same Portugal-vs-Brazil markers as tools/discover_creators.py, and the verdict is remembered.
/// Channels already in the app pass without a check.
class PtSearch {
  static final _pt = [
    RegExp(r'\b(estou|estás|está|estamos|estão|estava|estavas|estavam|esteve|ando|andas|anda|andamos|andam|continua|fico|fica|ficamos)\s+a\s+[a-zà-ú]+(ar|er|ir|or)\b'),
    RegExp(r'\b(fixe|fixes|miúd[oa]s?|rapariga|raparigas|telemóve[il]s?|autocarro|comboio|pequeno-almoço|gajo|gaja|gajos|bué|giro|gira|porreiro|chávena|frigorífico|casa de banho|sumo|propinas)\b'),
    RegExp(r'\b(tu|contigo|teu|tua|tens|estás|vais|queres|podes|sabes|fizeste|disseste)\b'),
  ];
  static final _br = [
    RegExp(r'\b(estou|está|estamos|estão|estava|estavam|tô|tá|tava)\s+[a-zà-ú]+ndo\b'),
    RegExp(r'\b(né|galera|celular|ônibus|onibus|moleque|bacana|tipo assim|garoto|garota|banheiro|café da manhã|geladeira|xícara|cê)\b'),
  ];
  static const _w = [3, 2, 1];

  /// (Portugal score, Brazil score) of spoken text.
  static (int, int) dialect(String text) {
    final t = text.toLowerCase();
    var pt = 0, br = 0;
    for (var i = 0; i < _pt.length; i++) {
      pt += _w[i] * _pt[i].allMatches(t).length;
    }
    for (var i = 0; i < _br.length; i++) {
      br += _w[i] * _br[i].allMatches(t).length;
    }
    return (pt, br);
  }

  /// null = too little Portuguese speech to tell.
  static bool? verdict(int pt, int br) => pt < 3 && br < 3 ? null : pt >= 3 && pt >= 2 * br;

  /// The channel's stated country and its speech together: Brazil is out; Portugal is in unless the speech is clearly
  /// Brazilian (many Brazilian creators live in Lisbon); no country (or another one, e.g. emigrants) = speech decides.
  static bool? regionVerdict(String? country, int pt, int br) => switch (country) {
        'Brasil' || 'Brazil' => false,
        'Portugal' => !(br >= 3 && br * 2 > pt),
        _ => verdict(pt, br),
      };

  static final _checks = <String, Future<bool>>{};

  /// Is this channel European Portuguese? [sample] is one of its videos (registered in store.online, so its
  /// captions are cached for playback too).
  static Future<bool> isPt(Store store, String cid, Video sample) {
    if (store.catalogCreators.any((c) => c.id == cid)) return Future.value(true);
    if (store.ptChannels[cid] case final known?) return Future.value(known);
    return _checks[cid] ??= () async {
      store.online.putIfAbsent(sample.id, () => sample);
      final (country, subs) = await (Online.country(cid), store.subtitles(sample.id)).wait;
      final (pt, br) = dialect(subs.map((c) => c.text).join(' '));
      final ok = regionVerdict(country, pt, br);
      if (ok != null) store.setPtChannel(cid, ok);
      return ok ?? false;
    }();
  }

  static Future<List<Map>> _search(String q, String params) async => [
        for (final (k, v) in Online.find(await Online.api('search', {'query': q, 'params': params}), const ['videoRenderer', 'channelRenderer'])) {...v, '_k': k},
      ];

  static String _text(Object? t) => t is Map ? (t['simpleText'] as String? ?? [for (final r in t['runs'] as List? ?? []) r['text']].join()) : '';

  static Future<List<Video>> videos(String q) async => [
        for (final r in await _search(q, 'EgIQAQ%3D%3D'))
          if (r['_k'] == 'videoRenderer' && r['videoId'] is String)
            Video.online(
              id: r['videoId'],
              title: _text(r['title']),
              channel: _text(r['ownerText']),
              cid: ((r['ownerText']?['runs'] as List?)?.firstOrNull?['navigationEndpoint']?['browseEndpoint']?['browseId']) as String?,
              duration: Online.secs(_text(r['lengthText'])),
            ),
      ];

  static Future<List<Creator>> channels(String q) async => [
        for (final r in await _search(q, 'EgIQAg%3D%3D'))
          if (r['_k'] == 'channelRenderer' && r['channelId'] is String)
            Creator(r['channelId'], _text(r['title']),
                ((r['thumbnail']?['thumbnails'] as List?)?.lastOrNull?['url'] as String?)?.replaceFirst(RegExp(r'^//'), 'https://')),
      ];

  /// European Portuguese results for [q], as each one passes the check: [Video]s and [Creator]s.
  /// [related]: similar ideas (Portuguese words) searched as well.
  static Stream<Object> run(Store store, String q, {List<String> related = const [], void Function(int done, int total)? progress}) async* {
    // YouTube's Portuguese results are mostly Brazilian even with Portugal as region; these variants surface Portugal.
    final vq = [q, '$q tuga', '$q portugal', '$q português de portugal', for (final r in related) '$r tuga'];
    final found = await Future.wait([for (final x in vq) videos(x), channels(q), channels('$q tuga')]);
    final seen = <String>{};
    final vids = found.take(vq.length).expand((l) => l).cast<Video>().toList();
    // channels already judged Brazilian are skipped without a request
    bool fresh(String cid) => store.ptChannels[cid] != false && seen.add(cid);
    final items = <Object>[
      for (final c in found.skip(vq.length).expand((l) => l).cast<Creator>())
        if (fresh(c.id)) c,
      for (final v in vids)
        if (v.cid != null && v.duration > 0 && store.ptChannels[v.cid] != false && seen.add(v.id)) v,
    ].take(80 + 15 * related.length).toList();
    var done = 0;
    progress?.call(0, items.length);
    // 4 checks at a time; results come out in the order they finish
    final out = StreamController<Object>();
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final it = items[next++];
        try {
          if (it is Video && await isPt(store, it.cid!, it)) out.add(it);
          if (it is Creator) {
            final sample = (await Online.latest(store, it)).where((v) => v.duration > 60).firstOrNull;
            if (sample != null && await isPt(store, it.id, sample)) out.add(it);
          }
        } catch (_) {}
        progress?.call(++done, items.length);
      }
    }

    Future.wait([for (var i = 0; i < 4; i++) worker()]).whenComplete(out.close);
    yield* out.stream;
  }
}
