import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'data.dart';

/// Saved-word sync. Cloud: one JSON file the user picks through Android's file picker, so any installed drive
/// works (Google Drive, OneDrive, Dropbox, Nextcloud, Proton Drive...) with no accounts or API keys here.
/// Anki: notes go straight into AnkiDroid through its content provider (AnkiWeb then syncs them to desktop).
const _ch = MethodChannel('ls/sync');

/// Two-way merge by word. The copy reviewed last (later due date) wins; a deletion wins over a copy saved before it.
/// shortcut: an edited note/meaning on both devices keeps only the later-reviewed copy; add per-word edit times if that bites.
({List<SavedWord> words, Map<String, String> deleted}) mergeWords(
    List<SavedWord> local, Map<String, String> localDeleted, List<SavedWord> remote, Map<String, String> remoteDeleted) {
  final deleted = {...localDeleted};
  remoteDeleted.forEach((k, v) {
    if (DateTime.tryParse(v) case final t? when deleted[k] == null || t.isAfter(DateTime.parse(deleted[k]!))) deleted[k] = v;
  });
  final mine = {for (final w in local) w.word: w};
  final byWord = <String, SavedWord>{...mine};
  for (final r in remote) {
    final o = byWord[r.word];
    if (o != null && !r.due.isAfter(o.due)) continue;
    // a recording path only means something on the device that made it (and a file path from outside must never be
    // played or deleted), so remote copies keep this device's own recording, if any
    byWord[r.word] = r..voice = o?.voice;
  }
  bool gone(SavedWord w) => DateTime.tryParse(deleted[w.word] ?? '')?.isAfter(w.added) ?? false;
  return (words: byWord.values.where((w) => !gone(w)).toList()..sort((a, b) => b.added.compareTo(a.added)), deleted: deleted);
}

/// Reads a sync file: {"words": [...], "deleted": {...}} or a plain JSON export (a list of words).
({List<SavedWord> words, Map<String, String> deleted}) parseSyncFile(String text) {
  if (text.trim().isEmpty) return (words: <SavedWord>[], deleted: <String, String>{});
  final j = jsonDecode(text);
  final list = j is Map ? j['words'] : j;
  if (list is! List) throw const FormatException('Not a LinguaScroll words file');
  final deleted = <String, String>{
    if (j is Map && j['deleted'] is Map)
      for (final e in (j['deleted'] as Map).entries)
        if (e.key is String && e.value is String) e.key as String: e.value as String,
  };
  return (
    words: [
      for (final w in list)
        if (w is Map<String, dynamic> && w['word'] is String && (w['word'] as String).trim().isNotEmpty && (w['word'] as String).length <= 100)
          SavedWord.fromJson(_untrusted(w)),
    ],
    deleted: deleted,
  );
}

/// A word from a sync file: strings capped, a video id only if it looks like one, never a file path (voice).
Map<String, dynamic> _untrusted(Map<String, dynamic> w) => {
      for (final e in w.entries) e.key: e.value is String && (e.value as String).length > 4000 ? (e.value as String).substring(0, 4000) : e.value,
      'videoId': w['videoId'] is String && RegExp(r'^[A-Za-z0-9_-]{6,25}$').hasMatch(w['videoId']) ? w['videoId'] : null,
      'voice': null,
    };

extension Sync on Store {
  String? get syncName => pref('syncName');

  /// Lets the user create (or, on a second phone, pick) the sync file in any cloud drive. Returns false if cancelled.
  Future<bool> linkCloud({required bool create}) async {
    final r = await _ch.invokeMapMethod<String, String>('link', {'create': create});
    if (r == null) return false;
    setPref('syncUri', r['uri']);
    setPref('syncName', r['name']);
    await syncNow();
    return true;
  }

  Future<void> unlinkCloud() async {
    final uri = pref('syncUri');
    if (uri != null) await _ch.invokeMethod('unlink', {'uri': uri}).catchError((_) => null);
    for (final k in ['syncUri', 'syncName', 'syncStatus']) {
      setPref(k, null);
    }
  }

  /// Merges the cloud file into the saved words and writes the result back. Returns a status line.
  Future<String> syncNow() async {
    final uri = pref('syncUri');
    if (uri == null) return 'Not linked';
    _syncing = true;
    String status;
    try {
      // never overwrite a file we couldn't read or parse
      final remote = parseSyncFile(await _ch.invokeMethod<String>('read', {'uri': uri}) ?? '');
      final m = mergeWords(words, deletedWords, remote.words, remote.deleted);
      applySynced(m.words, m.deleted);
      await _ch.invokeMethod('write', {
        'uri': uri,
        'text': jsonEncode({'app': 'LinguaScroll', 'version': 1, 'words': [for (final w in m.words) w.toJson()..remove('voice')], 'deleted': m.deleted}),
      });
      status = 'Synced ${m.words.length} words · ${_hm(DateTime.now())}';
    } on PlatformException catch (e) {
      status = 'Sync failed: ${e.message ?? e.code}';
    } on FormatException catch (e) {
      status = 'Sync failed: ${e.message}';
    } catch (e) {
      status = 'Sync failed: $e';
    } finally {
      _syncing = false;
      _seen = wordsVersion;
    }
    setPref('syncStatus', status);
    return status;
  }

  bool get ankiAuto => pref('ankiAuto') == '1';
  set ankiAuto(bool v) => setPref('ankiAuto', v ? '1' : null);

  /// Syncs at start, when the app comes back to the screen (words saved on another phone), and a few seconds after
  /// any change to the saved words. AnkiDroid gets new words too when the user turned that on.
  void startAutoSync() {
    Timer? t;
    _seen = wordsVersion;
    void changed() {
      t?.cancel();
      t = Timer(const Duration(seconds: 5), () async {
        if (pref('syncUri') != null) await syncNow();
        // only with access already granted: never ask for a permission from the background
        if (ankiAuto && words.isNotEmpty && await ankiState().catchError((_) => 'missing') == 'ok') await sendToAnki().catchError((_) => 0);
      });
    }

    addListener(() {
      if (_syncing || _seen == wordsVersion) return;
      _seen = wordsVersion;
      changed();
    });
    // the binding keeps the listener for the app's lifetime
    AppLifecycleListener(onResume: () {
      if (pref('syncUri') != null && !_syncing) syncNow();
    });
    if (pref('syncUri') != null) syncNow();
  }

  // ---- AnkiDroid ----
  /// 'ok', 'permission' (AnkiDroid installed, access not granted yet) or 'missing'.
  Future<String> ankiState() async => await _ch.invokeMethod<String>('ankiState') ?? 'missing';
  Future<bool> ankiPermission() async => await _ch.invokeMethod<bool>('ankiPermission') ?? false;

  /// Adds every saved word AnkiDroid doesn't have yet (deck "LinguaScroll Português"). Returns how many were added.
  Future<int> sendToAnki() async {
    String h(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    return await _ch.invokeMethod<int>('ankiAdd', {
          'notes': [for (final w in words) [h(w.word), h(w.context), h(w.meaning), h(w.ipa ?? ''), h(w.note)]],
        }) ??
        0;
  }
}

// one Store per app
var _syncing = false;
var _seen = 0;
String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
