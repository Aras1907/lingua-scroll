<p align="center"><img src="docs/icon.png" width="96" alt="LinguaScroll icon"></p>

# LinguaScroll: doomscroll your way to European Portuguese

An Android app that works like YouTube, except every video and short is in the one language you're
learning. Subtitles are **human-made** and every word in them is tappable.

**Language available now:** 🇵🇹 European Portuguese (pt-PT). Spanish, French, German and Italian are
listed as "coming soon".

## Install on your phone

1. Open the [latest release](../../releases/latest) on your phone and download `LinguaScroll-vX.Y.Z-arm64.apk` (use the `arm32` file only on very old phones).
2. Open the file. Android will ask you to allow installs from your browser/file manager: allow it.
3. Open **LinguaScroll**, pick *Português (Portugal)*, pick a few interests, and start scrolling.

Requires Android 7.0+ (arm64 phones, which is almost every phone since 2017) and an internet connection
for video.

## Features

| | |
|---|---|
| **Home** | YouTube-style feed with category chips (For you, All, Easy, Grammar, History, Talks, …), search, and a Shorts shelf. |
| **Shorts** | Full-screen vertical swipe feed of 25–60 s clips that start and end on full sentences. Auto-advances. Tap to pause. |
| **Watch** | Player + big live subtitle panel with *previous / replay / next line* and *0.5–1.25× speed*, a tappable transcript that follows the video, and **Up next** recommendations. Subtitles also show in fullscreen. |
| **Tap any word** | Video pauses, a sheet shows Portugal IPA, part of speech, definitions, the base word (*falou → falar*), usage tags (*Brazil only*, *informal*), an example, and the sentence it came from. Speaker button for text-to-speech. |
| **Ways to learn it** | Polyglot methods in one place: sentence mining + spaced repetition, shadowing (replay the line), native pronunciations (Forvo), Portuguese-Portuguese dictionaries (Priberam, Infopédia), many example sentences (Reverso), conjugation tables (Conjuga-me), images, and your own mnemonic note. |
| **Words** | Saved words with their context sentence and a link back to the exact moment in the video. Spaced-repetition flashcards (word in its sentence → meaning; Again / Hard / Good / Easy). Swipe to delete with undo. |
| **Export** | Anki (TSV, ready to import), CSV (Excel/Sheets), JSON (backup), Markdown, plain text. Share to any app or copy to the clipboard. |
| **Recommendations** | Optional. Ranks the feed and Shorts by your chosen interests plus what you watch (recent views count more). Everything is computed on the phone. |

## Subtitles: human first, automatic clearly labelled

- **Human subtitles** (most of the catalog): written by the video's creator. Any errors left are the
  creator's own small timing or editing choices, not misheard words.
- **Auto subtitles**: detected automatically by YouTube's speech recognition. They bring in many more
  videos and real vertical Shorts from European Portuguese teachers (Practice Portuguese, Portuguese Lab).
  Speech recognition is never 100% accurate, especially with European Portuguese's reduced vowels, so
  these are marked *Auto subtitles: may contain mistakes*. Turn them off in **You → Include
  auto-subtitled videos**.

Sources today: *Portuguese With Leo* (European Portuguese teacher, captions written by him) and
TEDx talks recorded at events in Portugal with Portuguese captions. Brazilian events (e.g. TEDxPortoAlegre),
talks whose audio isn't Portuguese, and videos that can't be embedded are filtered out.

## Other platforms (TikTok, Instagram, Facebook)

Investigated and deliberately not included yet:

- **No captions at all.** TikTok, Instagram Reels and Facebook videos from Portuguese creators have no
  caption tracks to download (checked with yt-dlp on Practice Portuguese's TikTok: zero subtitle tracks).
  Subtitles would have to come from running speech recognition (e.g. Whisper) on the audio ourselves.
  Many of the same creators publish the same Shorts on YouTube, and those are already in the app with auto subtitles.
- **No timing from the player.** Instagram and Facebook embeds don't tell the app the current playback
  time, so tappable subtitles can't be synced. TikTok's embed player does, so TikTok is the most
  realistic next platform *if* machine-made subtitles, clearly labelled, are acceptable.
- Instagram can't be accessed without logging in.

## Build it yourself

```bash
flutter pub get
flutter analyze && flutter test
flutter build apk --release --target-platform android-arm64   # phone
flutter build apk --debug --target-platform android-x64       # emulator
```

Refreshing content (videos, subtitles, dictionary) is documented in [CLAUDE.md](CLAUDE.md#commands).

## Credits & licences

- Code: MIT (see `LICENSE`).
- Videos are streamed from YouTube with the official embedded player and belong to their creators.
  Subtitle text belongs to the video creators and is bundled only to display alongside their video.
- Dictionary data: [Wiktionary](https://en.wiktionary.org) via [kaikki.org](https://kaikki.org), licensed
  CC BY-SA 4.0; `assets/dict.json` is a derived work under the same licence.

Security notes: [SECURITY.md](SECURITY.md).
