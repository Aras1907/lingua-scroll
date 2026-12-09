# CLAUDE.md

Guidance for Claude Code (and humans) working in this repo.

## What this is

**LinguaScroll** — a Flutter (Android) app to doomscroll real videos in *one* target language, with
subtitles where every word is tappable. Current language: **European Portuguese (pt-PT)**.

- Home: YouTube-like feed (category chips, search, "For you" recommendations, Shorts shelf).
- Shorts: vertical swipe feed of real YouTube Shorts, TikToks (official embed player) and 25–60 s clips.
- Word-by-word sync: the spoken word is highlighted live (`Cue.wordStarts`, `SubtitleLine(cue:, pos:)`).
- Watch: player + live subtitle panel (prev/replay/next line, speed) + tappable transcript + "Up next".
- Tap a word → bottom sheet: pt-PT IPA, definitions, lemma ("form of falar"), the sentence it came from,
  text-to-speech, and polyglot study methods (sentence mining + SRS, shadowing, Forvo, Priberam,
  Infopédia, Reverso, conjugation, images, mnemonic note).
- Words tab: saved words, SM-2 spaced-repetition review (word + its sentence → meaning), export to Anki TSV / CSV / JSON /
  Markdown / plain text via the share sheet or clipboard.

## Subtitle accuracy: two tiers, always labelled

1. **Human subtitles** (`captions: "pt-PT"|"pt"`): caption tracks written by the creator
   (`tools/sources.txt`, fetched with `--write-subs`). Always preferred.
2. **Auto subtitles** (`captions: "auto"`), only for `AUTO_CHANNELS` (European Portuguese teachers):
   - **Whisper large-v3** via whisper.cpp (`tools/transcribe.sh`, local + free, GPU through Vulkan) for every
     item up to 10 min, incl. TikToks. VAD (`--vad`) and `-mc 0` stop Whisper's hallucination/repeat loops;
     `build_catalog.py` also drops known junk lines (`WHISPER_JUNK`, e.g. "amara.org").
   - YouTube's own ASR (`pt-orig`) as fallback for longer videos.

The UI always labels tier 2 ("Auto subtitles: may contain mistakes" on Watch and Shorts, "Auto subs" on
cards). Users can hide it in You → "Include auto-subtitled videos" (`Store.showAuto`; `Store.videos` and
`Store.clips` are already filtered). No subtitle system is 100% accurate; human captions are the closest.

**Word timing** (4th element of each cue: word start offsets in ms, one per `tokenize` word):
human lines are aligned (`align()`, difflib) to YouTube's per-word ASR timestamps or to Whisper words, so the
text stays human and only the times are machine-made. Whisper lines use DTW token times (`-dtw large.v3`).
Lines without timing are estimated in the app (`Cue.wordStarts`). `WORD` in build_catalog.py must stay
identical to `_token` in data.dart, or offsets attach to the wrong words.

TikTok plays through `lib/tiktok.dart` (official `player/v1` iframe; position via postMessage).
Instagram/Facebook embeds don't report playback time, so subtitles can't be synced there (README "Other platforms").

## Layout

```
lib/
  main.dart        App, theme, onboarding (language → interests → recommendations), tab shell, profile
  data.dart        Models (Video, Clip, Cue, Entry, SavedWord), Store (ChangeNotifier + SharedPreferences),
                   Dictionary (bundled + Wiktionary online fallback), recommender, SRS, exporters
  home.dart        Feed, chips, search (English → Portuguese via Dictionary.toPortuguese), Shorts shelf, openVideo()
  shorts.dart      Vertical PageView; only the visible page owns a WebView (RAM). _ShortPlayer (YouTube),
                   TikTokShort, shared _ShortLayout; openTikTok() for TikToks opened from Home
  watch.dart       WatchPage; CaptionSync (player-agnostic: position → cue/word, interpolated between
                   reports) + YoutubeSync (youtube_player_iframe implementation)
  tiktok.dart      TikTokPlayer: TikTok embed iframe in a WebView, events over the `Tt` JS channel
  word_sheet.dart  Tappable SubtitleLine, word bottom sheet, TTS, allow-listed external links
  vocab.dart       Saved words, export, ReviewPage (flashcards)
  pronounce.dart   Per-word pronunciation: plays only the word's part of the video (SavedWord.clip, from
                   wordClip()), nudge start/end, or the user's own recording (record + audioplayers); Reset warns
  subs.dart        Subscriptions tab + CreatorsPage (search YouTube, TikTok @handle/link, bundled creators; also You → Creators)
  online.dart      Online: live YouTube (Online.api = youtubei web API, hl pt-PT/gl PT: search + channel Videos tab;
                   youtube_explode_dart only for captions/handles) + TikTok creator embed page. PtSearch: Home search on
                   all of YouTube, kept to European Portuguese by the channel's stated country (Online.country, About panel:
                   Brasil = out) plus its speech captions (same markers as tools/dialect.py): PtSearch.regionVerdict; verdicts in
                   Store.ptChannels). Catalog creators pass without a check
  live.dart        Live TV: liveChannels, liveVideoId() (channel /live page), LiveWatchPage reads YouTube's caption DOM from
                   the same-origin player iframe; fallback = LiveAsrService (Kotlin: AudioPlaybackCapture → SpeechRecognizer)
  quiz.dart        Flashcard test: buildQuiz (meaning / fill-the-gap, 4 options), saved words or words from watched videos;
                   TypeQuizPage: EN → type PT (checkTyped, hintFor, SavedWord.altPt, Dictionary.wordsMeaning synonyms), PT → EN check-only
  sync.dart        Word sync: mergeWords (per word, later due wins, tombstones in Store.deletedWords) through a SAF file
                   in any cloud drive (MainActivity "ls/sync", reads capped at 20 MB), auto-sync on wordsVersion change and on
                   app resume; the file is untrusted (_untrusted: no voice path, video id pattern, 4000-char strings).
                   No OAuth/tokens in the app: users sign in inside their drive app. AnkiDroid via its content provider
                   (optional auto-send, only with access already granted)
  discover.dart    Background interest sync: PtSearch per interest (own keywords + chosen topics via topicQueries) →
                   Store.interestVideos (persisted), feeds For you and chips; progress as a system notification
                   ("ls/notify" in MainActivity, POST_NOTIFICATIONS) and a bar on Home; on start if >12 h or interests changed
  widgets.dart     Pill, VideoThumb, VideoCard, VideoRow, SubscribeButton
assets/
  catalog.json     {language, videos[], clips[]}: generated, don't hand-edit
  subs/<id>.json   [[startMs, endMs, text, [wordOffsetMs...]?], ...]: generated
  thumbs/<id>.jpg  TikTok thumbnails (their CDN URLs expire): generated
  dict.json        compact pt→en dictionary limited to words in the subtitles: generated
tools/
  sources.txt          channels/searches with human captions (pt-PT only)
  sources_auto.txt     pt-PT channels fetched with YouTube auto-captions
  fetch_content.sh     yt-dlp: info.json + human pt captions + pt-orig ASR (word timing) as json3
  discover_creators.py finds European Portuguese YouTube creators (seeds + searches) and keeps those whose speech
                       scores Portugal over Brazil ("estou a fazer" vs "estou fazendo", fixe/né...) → creators.txt
  tv_queries.txt       searches for official pt-PT TV/kids (dubbed cartoons)/streamer channels → tv.txt (reviewed by hand)
  more_queries.txt     2nd creator search (memes, gaming, streamers, reactions, niches): QUERIES=tools/more_queries.txt
  tv.txt               those channels: allowed like creators, topic "TV & Cartoons"
  dialect.py           Portugal-vs-Brazil speech markers (score), shared by the discovery scripts
  discover_tiktok.py   TikTok accounts of creators.txt (same handle + matching display name, public embed), then
                       their Whisper transcripts scored by dialect.py → tiktok.txt (handles build_catalog allows)
  fetch_creators.sh    more videos (1–20 min) + Shorts per verified creator, pt-orig captions: < tools/creators.txt
  creators.txt         verified creators (channel ids); build_catalog allows them with auto subtitles, topic "Creators"
  transcribe.sh        whisper.cpp large-v3 (+VAD, DTW word times) → <raw>/<id>.whisper.json; YouTube or TikTok URLs
  build_catalog.py     raw → catalog.json + subs/ + clips; filters non-PT TEDx, Brazil-titled, non-embeddable
  build_dictionary.py  kaikki.org Wiktionary JSONL → dict.json (streams 600 MB, ~35 MB RAM)
  make_icon.py         launcher icons
test/widget_test.dart  unit tests: cueAt, tokenize, SRS, export escaping (incl. CSV injection)
```

## Commands

```bash
flutter analyze && flutter test

# Refresh content (dev machine only; needs yt-dlp + node, ~1 req/s)
RAW=/some/scratch/raw; RAWAUTO=/some/scratch/rawauto
tools/fetch_content.sh "$RAW"                 # human captions
AUTO=1 tools/fetch_content.sh "$RAWAUTO"      # YouTube auto-captions (pt-orig)
# Whisper (free, local): build whisper.cpp with -DGGML_VULKAN=ON into ~/development/tools/whisper.cpp and put
# ggml-large-v3-q5_0.bin + ggml-silero-v5.1.2.bin in ~/development/tools/models. ONE job at a time (4 GB VRAM).
GGML_VK_VISIBLE_DEVICES=1 tools/transcribe.sh "$RAWW" < urls.txt   # 1 = the NVIDIA GPU on this box
yt-dlp --skip-download --write-thumbnail --convert-thumbnails jpg -o "$RAWW/%(id)s.%(ext)s" -a tiktok_urls.txt
python3 -I tools/discover_creators.py "$RAWC" tools/creators.txt tools/creator_seeds.txt  # ~2 h, resumable
QUERIES=tools/tv_queries.txt python3 -I tools/discover_creators.py "$RAWC" tools/tv.txt   # then keep official channels only
python3 -I tools/discover_tiktok.py find "$W" < tools/creators.txt   # → $W/tiktok_urls.txt (~3 s per lookup)
GGML_VK_VISIBLE_DEVICES=1 tools/transcribe.sh "$RAWT" < "$W/tiktok_urls.txt"
python3 -I tools/discover_tiktok.py verify "$RAWT" "$W/tiktok_cands.tsv" > tools/tiktok.txt
python3 -I tools/build_catalog.py "$RAW" "$RAWW" "$RAWAUTO" "$RAWC" assets   # first dir wins per file name
curl -L -o /some/scratch/pt.jsonl https://kaikki.org/dictionary/Portuguese/kaikki.org-dictionary-Portuguese.jsonl
python3 -I tools/build_dictionary.py /some/scratch/pt.jsonl assets

# Emulator (x86_64) debug build: one ABI keeps RAM/time down
flutter build apk --debug --target-platform android-x64
adb install -r build/app/outputs/flutter-apk/app-debug.apk

# Release APK for phones (arm64), signed with android/key.properties if present
flutter build apk --release --target-platform android-arm64
```

## Low-RAM machine

The dev box has ~16 GB shared with an emulator. `android/gradle.properties` caps Gradle at 2 GB heap,
2 workers, Kotlin daemon 1 GB. Don't raise these, don't build all ABIs at once, and don't run two
Gradle builds in parallel.

## Conventions

- No state-management package: one `Store` ChangeNotifier + `ListenableBuilder` at the root.
- Don't call `store.*` setters from `initState` synchronously (it notifies during build); use a
  post-frame callback (see `WatchPage.initState`).
- `youtube_player_iframe` draws its WebView in an **overlay above the page**: never stack Flutter widgets on
  top of the player (they get hidden) and don't rely on parent gesture detectors over it. Shorts lays
  player/subtitle/info out in a Column and forwards swipes/taps from the page via the `LsGesture` JS channel.
- YouTube's own captions are unloaded on play (`YoutubeSync.startSync`); the app draws its own.
- TikTok player: the HTML is loaded with baseUrl `https://www.tiktok.com/` (otherwise its cookies are third-party,
  blocked, and it shows "Unable to load player"). Its cookie banner is hidden by CSS (it can't be tapped).
  Never load `player/v1` top-level: on mobile it shows an "open the app" page instead of the video.
- Theme follows the system (`themeMode: ThemeMode.system`): use `colorScheme` colours, not hard-coded ones, except over
  video (black panels, Shorts) where white text is right. The spoken-word box is a fixed light green with dark text in both.
- Online videos (`Video.online`, `captions: 'online'`) live in `Store.online` for the session only; `Store.subtitles`
  fetches their captions live. Creator keys: YouTube channel id, `tt:<handle>` for TikTok (`Video.creatorId`).
- Never add unlicensed sources (sites re-hosting films/cartoons such as TVParaPobres): official channels only.
- Sync files and other device data are untrusted: never take a file path (`SavedWord.voice`) from them.
- External links: only fixed `https` hosts in `word_sheet.dart`, words always `Uri.encodeComponent`-ed.
- Online dictionary text is rendered as plain `Text` (HTML stripped), never as HTML.
- Adding a language: add sources + a `languages` entry with `ready: true`, generate assets per
  language (catalog/dict are pt-PT only today), and swap the TTS locale and dictionary links.

## Releases

`gh release create vX.Y.Z build/app/outputs/flutter-apk/app-release.apk`. The release keystore lives
outside the repo (`~/.android-keys/linguascroll.jks`, referenced by git-ignored `android/key.properties`).
Back it up: updates must be signed with the same key.
