# Security notes

Review done on 2026-12-07 for v1.0.0, updated for v1.1.0 and v1.2.0 (TikTok player, Whisper pipeline). Scope: the Flutter app, Android config and the content tools.

## Threat model in one paragraph

The app has no backend, no accounts and no API keys. Everything it ships is static data (catalog,
subtitles, dictionary). At runtime it talks to YouTube (embedded player, thumbnails), TikTok (official embed player) and, only when a
tapped word isn't in the bundled dictionary, to `en.wiktionary.org`. For creators the user follows it also
reads YouTube (channel search, latest uploads, caption tracks; through `youtube_explode_dart`, no API key) and
TikTok's public creator embed page (`www.tiktok.com/embed/@handle`). User data (saved words, history,
followed creators, settings) stays on the device in SharedPreferences; nothing identifies the user in these requests.

## What was checked and how it is handled

| Area | Risk | Handling |
|---|---|---|
| Secrets | Keystore/passwords committed | Keystore lives in `~/.android-keys/`; `android/key.properties`, `*.jks`, `*.keystore` are git-ignored. No API keys exist. |
| Network | Cleartext traffic | `android:usesCleartextTraffic="false"`; all URLs are `https`. |
| WebView | Navigation to arbitrary pages inside the app | `youtube_player_iframe` uses a navigation delegate that blocks navigation; YouTube links open in the external browser. Shorts pages set `PointerEvents.none` and wrap the WebView in `IgnorePointer`. |
| JS bridge (Shorts) | Page script calling into the app | One channel, `LsGesture`, used to forward swipes and taps on the video. The handler accepts only the strings `up`, `down` and `tap` (next/previous item, play/pause) and ignores anything else, so the worst a frame could do is skip a video. |
| TikTok player | Page in the WebView doing more than playing the video | `lib/tiktok.dart` loads a fixed HTML page holding TikTok's official `player/v1` iframe. The video id is checked against `^\d{5,25}$` before it goes into the HTML. Main-frame navigation away from that page is blocked, so profile/"watch on TikTok" links can't take over the app. Touches go to Flutter (`IgnorePointer`). |
| TikTok bridge | Messages from other frames | The page forwards only `postMessage` events whose `origin` is `https://www.tiktok.com` and that carry `x-tiktok-player`; Flutter `jsonDecode`s them in a try/catch and acts only on `onPlayerReady`, `onCurrentTime` (a number) and `onStateChange` (a number). Commands are sent with `jsonEncode`d arguments. |
| TikTok cookies | Tracking | The player page is given TikTok's origin so the player's own (first-party) cookies work; third-party cookies are enabled for that WebView only. TikTok's cookie banner is hidden and never answered, so TikTok only sets essential cookies. |
| YouTube captions | YouTube drawing its own auto-translated captions over the video | `unloadModule('captions')` on every play, so only the app's labelled subtitles show. |
| External links | Opening attacker-controlled URLs | Only fixed hosts (Forvo, Priberam, Infopédia, Reverso, Conjuga-me, Google Images) are built in `word_sheet.dart`; the word is `Uri.encodeComponent`-ed. |
| Online dictionary | HTML/script injection from Wiktionary responses | Tags are stripped and the result is rendered as plain `Text` (no HTML widget). 6 s connect / 8 s read timeouts. |
| Export | CSV formula injection (`=HYPERLINK(...)` in Excel/Sheets) | Cells starting with `= + - @ tab CR` are prefixed with `'` (unit-tested). TSV strips tabs/newlines inside fields. |
| Export files | Leaking to shared storage | Written to the app's private temp dir and handed to the system share sheet; nothing is written to public storage. |
| Permissions | Over-permissioning | `INTERNET`, and `RECORD_AUDIO` only for recording your own pronunciation of a saved word: requested at runtime the first time you tap Record, never in the background. No storage, location or camera permissions. |
| Voice recordings | Leaking or orphaned audio | Saved as `.m4a` in the app's private documents dir (`voice/w<timestamp>.m4a`: no user text in file names), max 10 s. Deleted on Reset, on re-record, and when the word is deleted (after the undo window). Never uploaded or shared. |
| Release build | Reverse engineering, debug flags | R8 minify + resource shrinking on; release is not debuggable; signed with a private release key. |
| Backups | User data in Android backups | Backup left enabled on purpose: the data is non-sensitive (saved vocabulary) and users expect it to survive a phone change. |
| Content tools | Untrusted downloads executed | `yt-dlp` output, Whisper JSON and the Wiktionary dump are treated as data only, parsed with `python3 -I`; nothing from them is executed. `tools/transcribe.sh` passes URLs after `--` and deletes downloaded audio right after transcription. |
| Live transcript | Capturing more than intended | `LiveAsrService` (not exported) records only media playback via `AudioPlaybackCaptureConfiguration` (USAGE_MEDIA/UNKNOWN). It never takes frames, and it stops with the page or from the notification. Android shows its own consent prompt every time. |
| Followed creators | Untrusted text/JSON from YouTube and TikTok | TikTok handles must match `^[A-Za-z0-9._]{2,24}$` and are put in the URL with `Uri.https`; video ids must be digits before they reach the player HTML; the embed JSON is parsed with `jsonDecode` and type-checked; titles and captions are shown as plain `Text`. All calls have timeouts and fail to an empty list. |
| Cloud sync | Untrusted sync file (it can be edited on any device or by anyone with access to the drive) | The user picks the file in Android's picker (Storage Access Framework); the app holds a grant for that one file only, no storage permission. The file is `jsonDecode`d and type-checked; a file that doesn't parse is never overwritten and local words are kept. Recording paths in the file are ignored (a path from outside is never played or deleted) and never written to it. |
| AnkiDroid | Access to the user's Anki collection | `com.ichi2.anki.permission.READ_WRITE_DATABASE`, asked at runtime only when "Send words to AnkiDroid" is tapped. The app reads deck/note-type names and the first field of its own note type (to skip duplicates) and only inserts notes into its own deck and note type. Fields are HTML-escaped. |

## Known limitations

- Cloud sync merges per word: the copy reviewed last wins, so an edit to the same word's note on two phones keeps
  only one. Drive apps upload the file on their own schedule.
- Following creators relies on unofficial YouTube access (`youtube_explode_dart`) and TikTok's embed page; either can
  change without notice. The app then shows "Nothing new found" and the bundled catalog keeps working.

- `youtube_player_iframe` 6.0.4 is no longer maintained (its successor `youtube_player` needs Dart ≥ 3.14).
  Re-evaluate when the Flutter SDK is upgraded.
- TikTok's embed player can change its message API or start refusing WebViews; the app then shows TikTok's error inside the player and nothing else breaks.
- Video availability depends on YouTube/TikTok; a creator can make a video private at any time.
- APKs from GitHub Releases are side-loaded. Check that the signing certificate stays the same
  between versions (`apksigner verify --print-certs`).

## Reporting

Open a GitHub issue with the label `security`, or contact the repo owner privately for anything sensitive.
