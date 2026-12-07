# CLAUDE.md

Guidance for Claude Code (and humans) working in this repo.

## What this is

**LinguaScroll** — a Flutter (Android) app to doomscroll real videos in *one* target language, with
subtitles where every word is tappable. Current language: **European Portuguese (pt-PT)**.

- Home: YouTube-like feed (category chips, search, "For you" recommendations, Shorts shelf).
- Shorts: vertical swipe feed of 25–60 s clips (and real Shorts when they have human captions).
- Watch: player + live subtitle panel (prev/replay/next line, speed) + tappable transcript + "Up next".
- Tap a word → bottom sheet: pt-PT IPA, definitions, lemma ("form of falar"), the sentence it came from,
  text-to-speech, and polyglot study methods (sentence mining + SRS, shadowing, Forvo, Priberam,
  Infopédia, Reverso, conjugation, images, mnemonic note).
- Words tab: saved words, SM-2 spaced-repetition review (word + its sentence → meaning), export to Anki TSV / CSV / JSON /
  Markdown / plain text via the share sheet or clipboard.

## Subtitle accuracy: two tiers, always labelled

1. **Human subtitles** (`captions: "pt-PT"|"pt"`): caption tracks written by the creator
   (`tools/sources.txt`, fetched with `--write-subs`). Always preferred.
2. **Auto subtitles** (`captions: "auto"`): YouTube's own speech recognition, original-language track
   `pt-orig` (`tools/sources_auto.txt`, `AUTO=1 tools/fetch_content.sh`). Only for `AUTO_CHANNELS`
   (European Portuguese teachers). These bring real vertical Shorts. They can contain mistakes.

The UI always labels tier 2 ("Auto subtitles: may contain mistakes" on Watch and Shorts, "Auto subs" on
cards). Users can hide it in You → "Include auto-subtitled videos" (`Store.showAuto`; `Store.videos` and
`Store.clips` are already filtered). No subtitle system is 100% accurate; human captions are the closest.
The Shorts feed mixes real Shorts with 25–60 s clips of long videos cut on sentence boundaries (`make_clips`).

TikTok/Instagram/Facebook were evaluated: no human captions are available there, Instagram needs a
login, and Instagram/Facebook embeds don't report playback time (needed to sync subtitles).
See README "Other platforms".

## Layout

```
lib/
  main.dart        App, theme, onboarding (language → interests → recommendations), tab shell, profile
  data.dart        Models (Video, Clip, Cue, Entry, SavedWord), Store (ChangeNotifier + SharedPreferences),
                   Dictionary (bundled + Wiktionary online fallback), recommender, SRS, exporters
  home.dart        Feed, chips, search, Shorts shelf, openVideo()
  shorts.dart      Vertical PageView; only the visible page owns a WebView (RAM)
  watch.dart       WatchPage + CaptionSync mixin (position → cue via binary search `cueAt`)
  word_sheet.dart  Tappable SubtitleLine, word bottom sheet, TTS, allow-listed external links
  vocab.dart       Saved words, export, ReviewPage (flashcards)
  widgets.dart     Pill, VideoThumb, VideoCard, VideoRow
assets/
  catalog.json     {language, videos[], clips[]}: generated, don't hand-edit
  subs/<id>.json   [[startMs, endMs, text], ...]: generated
  dict.json        compact pt→en dictionary limited to words in the subtitles: generated
tools/
  sources.txt          channels/searches with human captions (pt-PT only)
  sources_auto.txt     pt-PT channels fetched with YouTube auto-captions
  fetch_content.sh     yt-dlp: info.json + human pt captions (json3) into a raw dir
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
python3 -I tools/build_catalog.py "$RAW" "$RAWAUTO" assets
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
- YouTube's own captions are unloaded on play (`CaptionSync.startSync`); the app draws its own.
- External links: only fixed `https` hosts in `word_sheet.dart`, words always `Uri.encodeComponent`-ed.
- Online dictionary text is rendered as plain `Text` (HTML stripped), never as HTML.
- Adding a language: add sources + a `languages` entry with `ready: true`, generate assets per
  language (catalog/dict are pt-PT only today), and swap the TTS locale and dictionary links.

## Releases

`gh release create vX.Y.Z build/app/outputs/flutter-apk/app-release.apk`. The release keystore lives
outside the repo (`~/.android-keys/linguascroll.jks`, referenced by git-ignored `android/key.properties`).
Back it up: updates must be signed with the same key.
