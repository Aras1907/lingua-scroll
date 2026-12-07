# Security notes

Review done on 2026-12-07 for v1.0.0, updated for v1.1.0. Scope: the Flutter app, Android config and the content tools.

## Threat model in one paragraph

The app has no backend, no accounts and no API keys. Everything it ships is static data (catalog,
subtitles, dictionary). At runtime it talks to YouTube (embedded player, thumbnails) and, only when a
tapped word isn't in the bundled dictionary, to `en.wiktionary.org`. User data (saved words, history,
settings) stays on the device in SharedPreferences.

## What was checked and how it is handled

| Area | Risk | Handling |
|---|---|---|
| Secrets | Keystore/passwords committed | Keystore lives in `~/.android-keys/`; `android/key.properties`, `*.jks`, `*.keystore` are git-ignored. No API keys exist. |
| Network | Cleartext traffic | `android:usesCleartextTraffic="false"`; all URLs are `https`. |
| WebView | Navigation to arbitrary pages inside the app | `youtube_player_iframe` uses a navigation delegate that blocks navigation; YouTube links open in the external browser. Shorts pages set `PointerEvents.none` and wrap the WebView in `IgnorePointer`. |
| JS bridge (Shorts) | Page script calling into the app | One channel, `LsGesture`, used to forward swipes and taps on the video. The handler accepts only the strings `up`, `down` and `tap` (next/previous item, play/pause) and ignores anything else, so the worst a frame could do is skip a video. |
| YouTube captions | YouTube drawing its own auto-translated captions over the video | `unloadModule('captions')` on every play, so only the app's labelled subtitles show. |
| External links | Opening attacker-controlled URLs | Only fixed hosts (Forvo, Priberam, Infopédia, Reverso, Conjuga-me, Google Images) are built in `word_sheet.dart`; the word is `Uri.encodeComponent`-ed. |
| Online dictionary | HTML/script injection from Wiktionary responses | Tags are stripped and the result is rendered as plain `Text` (no HTML widget). 6 s connect / 8 s read timeouts. |
| Export | CSV formula injection (`=HYPERLINK(...)` in Excel/Sheets) | Cells starting with `= + - @ tab CR` are prefixed with `'` (unit-tested). TSV strips tabs/newlines inside fields. |
| Export files | Leaking to shared storage | Written to the app's private temp dir and handed to the system share sheet; nothing is written to public storage. |
| Permissions | Over-permissioning | Only `INTERNET`. No storage, location, camera or mic permissions. |
| Release build | Reverse engineering, debug flags | R8 minify + resource shrinking on; release is not debuggable; signed with a private release key. |
| Backups | User data in Android backups | Backup left enabled on purpose: the data is non-sensitive (saved vocabulary) and users expect it to survive a phone change. |
| Content tools | Untrusted downloads executed | `yt-dlp` output and the Wiktionary dump are treated as data only, parsed with `python3 -I`; nothing from them is executed. |

## Known limitations

- `youtube_player_iframe` 6.0.4 is no longer maintained (its successor `youtube_player` needs Dart ≥ 3.14).
  Re-evaluate when the Flutter SDK is upgraded.
- Video availability depends on YouTube; a creator can make a video private at any time.
- APKs from GitHub Releases are side-loaded. Check that the signing certificate stays the same
  between versions (`apksigner verify --print-certs`).

## Reporting

Open a GitHub issue with the label `security`, or contact the repo owner privately for anything sensitive.
