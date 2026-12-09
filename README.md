<p align="center"><img src="docs/icon.png" width="96" alt="LinguaScroll icon"></p>

# LinguaScroll: doomscroll your way to European Portuguese

An Android app that works like YouTube, except every video and short is in the one language you're
learning. Subtitles are human-made where creators wrote them (Whisper otherwise, clearly labelled), every word is tappable and lights up as it is spoken.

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
| **Creators** | ~3,700 videos, Shorts and TikToks from 545 channels: European Portuguese creators verified from what they actually say (Portugal forms like *estou a fazer*, *fixe*, *miúdo* vs Brazilian ones), from memes, comedy, reactions, podcasts, gaming and streamers, official cartoons (Disney Junior, Patrulha Pata, Os Smurfs, Ruca) to football, food, music, news and vlogs, next to the teaching channels. Their subtitles are YouTube's speech recognition, labelled *Auto subs*. |
| **Home** | YouTube-style feed with category chips (For you, All, Easy, Grammar, History, Talks, …), search, and a Shorts shelf. **Search finds anything on YouTube, European Portuguese only**: subtitled videos in the app come first, then live YouTube results and creators. YouTube's Portuguese results are mostly Brazilian, so each channel is checked once from what is actually said in one of its videos ("estou a fazer", *fixe*, *tu* vs "estou fazendo", *né*, *galera*) and only Portugal passes. The channel's own stated country counts too: *Brazil* is out, *Portugal* is in unless the speech is clearly Brazilian. The verdict is remembered. **Type in English** (*football news*, *cooking*) and it searches in Portuguese (*futebol notícias*, *cozinha*). |
| **Shorts** | Full-screen vertical swipe feed: real YouTube Shorts, TikToks and 25–60 s clips of longer videos that start and end on full sentences. Every fourth item is a real short, taking turns between TikTok and YouTube. Auto-advances. Tap to pause. Words light up as they're spoken. |
| **Watch** | Player + big live subtitle panel with *previous / replay / next line* and *0.5–1.25× speed*, a tappable transcript that follows the video, and **Up next** recommendations. Subtitles also show in fullscreen. |
| **Tap any word** | Video pauses, a sheet shows Portugal IPA, part of speech, definitions, the base word (*falou → falar*), usage tags (*Brazil only*, *informal*), an example, and the sentence it came from. Speaker button for text-to-speech. |
| **Ways to learn it** | Polyglot methods in one place: sentence mining + spaced repetition, shadowing (replay the line), native pronunciations (Forvo), Portuguese-Portuguese dictionaries (Priberam, Infopédia), many example sentences (Reverso), conjugation tables (Conjuga-me), images, and your own mnemonic note. |
| **Words** | Saved words with their context sentence and a link back to the exact moment in the video. Spaced-repetition flashcards (word in its sentence → meaning; Again / Hard / Good / Easy). Swipe to delete with undo. |
| **Pronunciation** | Every saved word keeps its own few hundred milliseconds of the video: play just that word, with the speaker on screen. Wrong cut? Move its start/end. Or record your own voice (or anyone's) to use instead; *Reset* goes back to the clip after warning that the recording will be deleted. |
| **Flashcard test** | 10-question tests on your saved words or on new words from the videos you watched (or "Test me on this video" on the watch page): pick the meaning, or pick the word that fills the gap in the real sentence. Misses go back into review; new words can be saved from the results. |
| **Type the answer** | Flashcards where you see the English (and the sentence with a gap) and type the Portuguese. **Hint** keeps what you typed up to the first wrong letter, corrects that letter and drops the rest (`ba` → `bo` for *bom*); **More hint** adds a letter. Checking catches missing accents, small typos and a missing word, and accepts other Portuguese words with the same meaning (it tells you which word the video used). Add your own accepted answers there, or under "Other accepted answers" when you tap a saved word. Flip to PT → EN to see the Portuguese and just check the meaning. |
| **Sync** | Words tab → cloud icon. Two-way, automatic sync of your words and review progress through one file in Google Drive, OneDrive, Dropbox, Nextcloud, Proton Drive or any drive app on the phone (no account in LinguaScroll: you sign in once in your drive's own app, and Android lets LinguaScroll open only that one file; no password or token is ever stored here). It also syncs whenever you come back to the app. "Send words to AnkiDroid" adds them as cards to a "LinguaScroll Português" deck, skipping ones already there; AnkiWeb syncs them on to Anki desktop. |
| **Export** | Anki (TSV, ready to import), CSV (Excel/Sheets), JSON (backup), Markdown, plain text. Share to any app or copy to the clipboard. |
| **Subscriptions** | Follow creators: search YouTube channels by name, add TikTok accounts by @handle or profile link, or pick from the Portuguese creators already in the app (also in *You → Creators you follow*). Their videos already in the app come first, then their latest uploads, fetched live. Live YouTube videos use YouTube's own caption track (still tappable and word-synced, labelled because it may be automatic or Brazilian); live TikToks play without subtitles. Followed creators are boosted in *For you*. |
| **Live TV** | Home → TV icon: Portuguese channels streaming on YouTube right now (Euronews em Português, Santuário de Fátima, Novo Tempo, CNN Portugal / RTP / CMTV / Porto Canal / Canal 11 / Rádio Comercial when they're live). A live transcript scrolls under the stream with tappable words. It uses YouTube's live captions when the stream has them. Otherwise, on Android 13+, *Transcribe on this phone* runs Android's own speech recognition on the stream's sound (you approve the screen-capture prompt; only the audio is used, never the microphone). This needs Portuguese (Portugal) speech recognition on the phone, or Google's free online recognizer. |
| **Varied feed** | No creator appears twice within six videos. Besides the topic chips you can add **any interest of your own** (*memes, anime, Benfica, true crime*): each one ranks matching videos up and gets its own chip on Home, English words are matched to Portuguese titles, and each interest's chip also searches YouTube live for it and for similar ideas (*cooking* → *cozinha*, *receita*), European Portuguese speakers only. **For you follows what you chose**: it takes turns between your interests, and the app searches YouTube for each of them in the background (a notification shows the progress; refreshed every 12 h and whenever your interests change). |
| **Light / dark** | Follows the phone's system setting. |
| **Recommendations** | Optional. Ranks the feed and Shorts by your chosen interests plus what you watch (recent views count more). Everything is computed on the phone. |

## Subtitles: human first, automatic clearly labelled

- **Human subtitles** (most of the catalog): written by the video's creator. Any errors left are the
  creator's own small timing or editing choices, not misheard words.
- **Auto subtitles**: transcribed by **Whisper large-v3** (OpenAI's open-source speech model, run
  locally with whisper.cpp, free) with voice-activity detection so it doesn't invent text in silences.
  It brings in real vertical Shorts and TikToks from European Portuguese teachers (Practice Portuguese,
  Portuguese Lab, Portuguese With Leo), with punctuation. YouTube's own auto-captions are the fallback for
  videos longer than 10 minutes. Speech recognition is never 100% accurate, especially with European
  Portuguese's reduced vowels, so these are marked *Auto subtitles: may contain mistakes*. Turn them off in
  **You → Include auto-subtitled videos**.

### Word-by-word sync

The word being spoken is highlighted live (turn it off in **You → Highlight words as they are spoken**).
- Human subtitles keep their human text; each word's time comes from aligning that text with YouTube's
  speech-recognition track of the same video, which has per-word timestamps.
- Whisper subtitles carry per-word timestamps from Whisper's DTW alignment.
- Lines with no measured timing spread the highlight over the line by word length.

Sources today: *Portuguese With Leo* (European Portuguese teacher, captions written by him) and
TEDx talks recorded at events in Portugal with Portuguese captions. Brazilian events (e.g. TEDxPortoAlegre),
talks whose audio isn't Portuguese, and videos that can't be embedded are filtered out.

## Other platforms (TikTok, Instagram, Facebook)

**TikTok is in the app since v1.2.0**: TikToks from European Portuguese teachers and from the verified Portuguese
creators' own TikTok accounts (same handle and name as their YouTube channel, speech checked) play in TikTok's official
embed player inside the Shorts feed, with Whisper subtitles (labelled *Auto subtitles*). Instagram and Facebook are
still out, for the reasons below.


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
