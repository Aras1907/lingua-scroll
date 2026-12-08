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

  /// YouTube channel search.
  static Future<List<Creator>> searchYouTube(String q) async {
    final r = await _yt.search.searchContent(q, filter: yte.TypeFilters.channel).timeout(const Duration(seconds: 15));
    return [for (final c in r.whereType<yte.SearchChannel>()) Creator(c.id.value, c.name, c.thumbnails.firstOrNull?.url.toString())];
  }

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

  static Future<List<Video>> _youtube(Creator c) async {
    final up = await _yt.channels.getUploadsFromPage(yte.ChannelId(c.id)).timeout(const Duration(seconds: 15));
    return [
      for (final v in up.take(20))
        Video.online(id: v.id.value, title: v.title, channel: c.name, cid: c.id, duration: v.duration?.inSeconds ?? 0),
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
          if (c.text.trim().isNotEmpty)
            Cue(c.offset.inMilliseconds, c.end.inMilliseconds, c.text.replaceAll('\n', ' ').trim()),
      ];
    } catch (_) {
      return const [];
    }
  }
}
