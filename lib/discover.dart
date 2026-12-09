import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'online.dart';

/// Background search of YouTube for the user's interests (European Portuguese speakers only, see [PtSearch]),
/// so "For you" and the interest chips have more than the bundled catalog. Progress shows in a system
/// notification ("ls/notify" in MainActivity) and on Home ([interestSync]). Runs while the app is alive.
const _notify = MethodChannel('ls/notify');

/// Chosen topics as Portuguese searches. Learning topics (grammar, vocabulary…) stay with the bundled catalog.
const topicQueries = {
  'Daily life': 'vlog dia a dia', 'Arts': 'arte', 'Gaming & Streams': 'gaming', 'Culture': 'cultura portuguesa',
  'Mind & Health': 'saúde mental', 'Business': 'negócios', 'Talks': 'podcast', 'Comedy': 'humor', 'Travel': 'viagem',
  'Football': 'futebol', 'Science & Tech': 'ciência', 'History': 'história', 'Society': 'sociedade', 'Food': 'receitas',
  'TV & Cartoons': 'desenhos animados',
};

/// Progress 0–1 while a sync runs, null otherwise.
final interestSync = ValueNotifier<double?>(null);
var _again = false;

extension InterestSync on Store {
  /// Interests to search: the user's own keywords and the chosen topics that have a search.
  List<String> get searchInterests => {...customInterests, for (final t in interests) if (topicQueries.containsKey(t)) t}.toList();
  String get _key => ([...searchInterests]..sort()).join('|');

  /// Syncs now if the interests changed or the last sync is over 12 h old, and again whenever they change.
  void startInterestSync() {
    interestVideos; // load earlier finds (registers them for playback and history)
    Timer? t;
    var key = _key;
    addListener(() {
      if (_key == key) return;
      key = _key;
      t?.cancel();
      t = Timer(const Duration(seconds: 3), syncInterests);
    });
    final last = DateTime.tryParse(pref('interestSyncAt') ?? '');
    if (pref('interestSyncKey') != key || last == null || DateTime.now().difference(last).inHours >= 12) syncInterests();
  }

  Future<void> syncInterests() async {
    if (interestSync.value != null) {
      _again = true; // interests changed mid-sync: run once more after
      return;
    }
    final list = searchInterests;
    interestSync.value = 0;
    try {
      if (list.isNotEmpty) await _notify.invokeMethod('permission').catchError((_) {});
      final found = <String, List<Video>>{};
      var total = 0, shown = DateTime(0);
      for (final (i, it) in list.indexed) {
        void report(double f) {
          interestSync.value = (i + f) / list.length;
          if (DateTime.now().difference(shown).inMilliseconds < 1500) return; // notifications are rate-limited
          shown = DateTime.now();
          _notify.invokeMethod('progress', {
            'title': 'Finding European Portuguese videos',
            'text': '$it (${i + 1}/${list.length}) · $total found',
            'percent': (interestSync.value! * 100).round(),
          }).catchError((_) {});
        }

        report(0);
        final vids = <Video>[];
        await for (final o in PtSearch.run(this, topicQueries[it] ?? it,
            related: relatedTerms(it, dict).take(2).toList(), progress: (d, n) => report(n == 0 ? 1 : d / n))) {
          if (o is Video && !o.short && vids.length < 30) vids.add(o);
        }
        found[it] = vids;
        total += vids.length;
      }
      // keep earlier finds if this run found nothing (offline)
      if (total > 0 || list.isEmpty) setInterestVideos(found);
      setPref('interestSyncKey', _key);
      setPref('interestSyncAt', DateTime.now().toIso8601String());
      if (list.isNotEmpty) {
        await _notify.invokeMethod('done', {
          'title': total > 0 ? 'Your feed is ready' : 'Could not reach YouTube',
          'text': total > 0 ? '$total new European Portuguese videos for ${list.join(', ')}' : 'Will try again later.',
        }).catchError((_) {});
      }
    } finally {
      interestSync.value = null;
    }
    if (_again) {
      _again = false;
      unawaited(syncInterests());
    }
  }
}
