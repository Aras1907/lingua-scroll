#!/usr/bin/env python3
"""Turn yt-dlp output (info.json + pt captions in json3) into app assets.

Usage: python3 -I tools/build_catalog.py <raw_dir>... <assets_dir>
Writes <assets_dir>/catalog.json, <assets_dir>/subs/<id>.json ([[startMs, endMs, text, [wordOffsetMs...]], ...])
and <assets_dir>/thumbs/<id>.jpg (TikTok only: its thumbnail URLs expire).
Subtitle source per video, best first:
  1. human captions (pt-PT/pt json3); word timing aligned from YouTube's ASR (pt-orig) or Whisper when present
  2. Whisper large-v3 (<id>.whisper.json from tools/transcribe.sh), only for AUTO_CHANNELS and verified creators (tools/creators.txt)
  3. YouTube auto-captions (pt-orig json3), only for AUTO_CHANNELS and creators
2 and 3 are marked "captions": "auto" so the app can label and filter them.
The 4th cue element holds each word's start (ms after the cue start), one per WORD match: the app's karaoke highlight.
"""
import difflib, glob, json, os, re, subprocess, sys

RAWS, OUT = sys.argv[1:-1], sys.argv[-1]
for d in ("subs", "thumbs"):
    os.makedirs(os.path.join(OUT, d), exist_ok=True)
FILES = {}  # basename -> path; the first raw dir given wins
for r in RAWS:
    for p in glob.glob(os.path.join(r, "*")):
        FILES.setdefault(os.path.basename(p), p)
WORD = re.compile(r"[A-Za-zÀ-ÖØ-öø-ÿ]+(?:-[A-Za-zÀ-ÖØ-öø-ÿ]+)*")  # must match _token in lib/data.dart

AUTO_CHANNELS = {"Practice Portuguese", "Portuguese Lab", "Portuguese With Leo"}  # all European Portuguese teachers
ALLOWED_CHANNELS = {"Portuguese With Leo", "Practice Portuguese", "Portuguese Lab", "TEDx Talks"}
# Only TEDx events held in Portugal (TEDxPorto must not match TEDxPortoAlegre, which is Brazilian).
PT_TEDX = re.compile(r"TEDx(" + "|".join([
    "Lisboa", "Porto", "Coimbra", "Braga", "Aveiro", "UMinho", "Faro", "Oporto", "FCTUNL", "ISTAlameda", "Sintra", "Cascais",
    "Viseu", "Leiria", "[EÉ]vora", "Set[uú]bal", "Funchal", "Madeira", "A[cç]ores", "Guimar[aã]es", "Matosinhos", "Algarve",
    "ISCTEIUL", "ULisboa", "UPorto", "NovaSBE", "Bel[eé]m", "Almada", "Oeiras", "Covilh[aã]", "Espinho", "PontaDelgada",
    "VianadoCastelo", "Bragan[cç]a", "CasteloBranco", "Tomar", "Santar[eé]m", "Portim[aã]o", "Amadora", "Carcavelos", "NSE",
    "IPLeiria", "UAlg", "UBI", "UTAD", "ESELx", "IPCA"]) + r")\b", re.I)
# European Portuguese native creators verified by tools/discover_creators.py ("<channel_id>\t<name>\t<score>")
_CREATORS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "creators.txt")
CREATORS = {l.split("\t")[0] for l in open(_CREATORS, encoding="utf-8") if l.startswith("UC")} if os.path.exists(_CREATORS) else set()
# Official pt-PT TV/kids channels (dubbed cartoons, series) found with QUERIES=tools/tv_queries.txt, reviewed by hand
_TV = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tv.txt")
TV = {l.split("\t")[0] for l in open(_TV, encoding="utf-8") if l.startswith("UC")} if os.path.exists(_TV) else set()
CREATORS |= TV
# TikTok accounts of those creators, matched by name and checked by speech (tools/discover_tiktok.py): "<handle>\t<name>\t<score>"
_TIKTOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tiktok.txt")
TIKTOK = {l.split("\t")[0].lower() for l in open(_TIKTOK, encoding="utf-8") if l.strip()} if os.path.exists(_TIKTOK) else set()
BRAZIL = re.compile(r"\b(brasil|brazil|brasileir[oa]s?|brazilian)\b", re.I)

# keyword -> topic. First matches win; every video gets at least one topic.
TOPICS = [
    ("Comedy", r"\b(humor|comédia|comedia|comedy|stand-?up|piadas?|sketch|sketches|engraçad[oa]s?|partidas?|apanhados)\b"),
    ("Football", r"\b(futebol|football|benfica|sporting|fc porto|golos?|liga portugal|ronaldo|seleção|selecao|champions)\b"),
    ("Grammar", r"verb|grammar|gramática|conjuga|preposi|pronome|subjun|pretérito|tense|plural|artigo|ser vs|ser e estar|saber vs|por vs"),
    ("Pronunciation", r"pronunc|sound|som |sotaque|accent|letter|letra|\bR\b"),
    ("Vocabulary", r"vocab|words?|palavras?|expressões|expressions|phrases?|slang|calão|idiom|swear|insult"),
    ("Conversation", r"conversa|conversation|diálogo|dialog|podcast|entrevista|interview|chat"),
    ("Culture", r"cultur|tradi|natal|christmas|festa|fado|santos"),
    ("History", r"históri|history|império|empire|revolu|25 de abril|salazar|século|descobrimentos|origem|origin"),
    ("Food", r"\b(comida|food|cozinha|receitas?|recipes?|restaurantes?|café|coffee|past[eé]is|pastel|bacalhau|vinhos?|wine|eat|eating|comer)\b"),
    ("Travel", r"viag|travel|turis|tourist|cidade|city|aeroporto|comboio|train|visit"),
    ("Daily life", r"rotina|routine|casa|home|trabalho|work|job|salário|wage|renda|rent|vida|life|dia a dia|shopping|supermercado"),
    ("Science & Tech", r"ciência|science|tecnolog|technology|espaço|space|digital|internet|dados|data|inteligência artificial|robô|física|biolog|cérebro|brain"),
    ("Society", r"sociedade|society|política|politic|educação|education|escola|school|igualdade|ambiente|environment|clima|climate"),
    ("Mind & Health", r"saúde|health|mental|felicidade|happiness|medo|fear|ansiedade|anxiety|sono|sleep|desporto|sport|corpo|amor|love"),
    ("Business", r"negócio|business|empre|startup|dinheiro|money|econom|carreira|career|liderança|leadership"),
    ("Arts", r"arte|art\b|música|music|cinema|filme|film|livro|book|literatura|poesia|poetry|teatro|design|fotografia|imagem"),
    ("Gaming & Streams", r"\b(gaming|gameplay|jogos?|minecraft|fortnite|gta|fifa|fc 2[0-9]|roblox|valorant|lol|stream|twitch|live)\b"),
    ("Learning tips", r"aprender|learn|estudar|study|flashcard|método|method|dicas|tips|fluent|fluente|exame|exam|teste|test|nível|level|a1|a2|b1|b2|c1"),
]
TOPIC_RX = [(t, re.compile(rx, re.I)) for t, rx in TOPICS]


def topics_for(title, tags, desc, channel, creator=False):
    # title and tags first; boilerplate channel descriptions would tag everything the same
    found = next((f for text in (title, tags, desc) if (f := [t for t, rx in TOPIC_RX if rx.search(text)])), [])
    if channel == "TEDx Talks":
        found.append("Talks")
    if creator:
        found = found[:3] + ["TV & Cartoons" if creator == "tv" else "Creators"]
    return found[:4] or ["Culture"]


CREDITS = re.compile(r"^(Transcrição|Tradução|Revisão|Revisora?|Legendagem|Legendas)\s*:", re.I)
# Whisper's known hallucinations on silence/music (it learned them from subtitle files)
WHISPER_JUNK = re.compile(r"amara\.org|legendas pela comunidade|legendas? (por|de) |transcrição e legendas|^\W*(música|aplausos|risos)\W*$|subscrev", re.I)


def cues_from_json3(path):
    data = json.load(open(path, encoding="utf-8"))
    cues = []
    for ev in data.get("events", []):
        segs = ev.get("segs")
        if not segs or "tStartMs" not in ev:
            continue
        # "[música]", "[aplausos]": speech-recognition sound tags, not words
        text = re.sub(r"\s+", " ", re.sub(r"\[[^\]]*\]", " ", "".join(s.get("utf8", "") for s in segs))).strip()
        if not text or CREDITS.match(text):  # TED translator credits, not speech
            continue
        start = int(ev["tStartMs"])
        end = start + int(ev.get("dDurationMs", 2000))
        if cues and cues[-1][2] == text and start - cues[-1][1] < 300:
            cues[-1][1] = end  # merge duplicated roll-up lines
            continue
        cues.append([start, end, text])
    # don't let a cue overlap the next one; overlapping makes the overlay flicker
    for a, b in zip(cues, cues[1:]):
        a[1] = min(a[1], b[0]) if b[0] > a[0] else a[1]
    return cues


def asr_words_json3(path):
    """YouTube ASR json3: every seg is a word with its own offset -> [(word, ms)]."""
    out = []
    for ev in json.load(open(path, encoding="utf-8")).get("events", []):
        for sg in ev.get("segs") or []:
            for m in WORD.finditer(sg.get("utf8", "")):
                out.append((m.group(0), int(ev.get("tStartMs", 0)) + int(sg.get("tOffsetMs", 0))))
    return out


def whisper_chunks(path):
    """whisper.cpp -ojf output -> [(space-delimited chunk, startMs)] using DTW token times."""
    chunks = []
    for seg in json.load(open(path, encoding="utf-8")).get("transcription", []):
        if WHISPER_JUNK.search(seg.get("text", "")) or CREDITS.match(seg.get("text", "").strip()):
            continue
        for tok in seg.get("tokens", []):
            t = tok.get("text", "")
            if t.startswith("[_") or not t:
                continue
            ms = tok["t_dtw"] * 10 if tok.get("t_dtw", -1) >= 0 else tok["offsets"]["from"]
            if t.startswith(" ") or not chunks:
                chunks.append([t.strip(), ms])
            else:
                chunks[-1][0] += t
    chunks = [c for c in chunks if c[0]]
    for a, b in zip(chunks, chunks[1:]):  # DTW can jitter backwards a little
        b[1] = max(b[1], a[1])
    return chunks


def word_offsets(text, chunks_ms, start):
    """Offset (ms from cue start) of each WORD in text, given the start of each space-delimited chunk."""
    pos, starts = 0, []
    for c, ms in chunks_ms:
        starts.append((pos, ms))
        pos += len(c) + 1
    out, k = [], 0
    for m in WORD.finditer(text):
        while k + 1 < len(starts) and starts[k + 1][0] <= m.start():
            k += 1
        out.append(max(0, starts[k][1] - start))
    return out


def cues_from_chunks(chunks):
    """Group timed chunks into subtitle lines: break at sentence ends, long lines or pauses."""
    cues, cur = [], []
    for k, (t, ms) in enumerate(chunks):
        cur.append((t, ms))
        nxt = chunks[k + 1][1] if k + 1 < len(chunks) else None
        text = " ".join(c for c, _ in cur)
        gap = None if nxt is None else nxt - ms
        if nxt is None or re.search(r"[.!?…]$", t) or (len(text) > 45 and re.search(r"[,;:]$", t)) or len(text) > 70 or gap > 1500:
            start = cur[0][1]
            end = nxt if gap is not None and gap <= 1500 else ms + 900
            cues.append([start, max(end, start + 600), text, word_offsets(text, cur, start)])
            cur = []
    return cues


def norm(w):
    return w.lower()


def align(cues, asr):
    """Give human-written cues word timing from a machine transcript (YouTube ASR or Whisper) of the same audio.
    The text stays human; only the times come from the machine. Unmatched words are interpolated."""
    hw = [(ci, m.group(0)) for ci, c in enumerate(cues) for m in WORD.finditer(c[2])]
    times = [None] * len(hw)
    sm = difflib.SequenceMatcher(None, [norm(w) for _, w in hw], [norm(w) for w, _ in asr], autojunk=False)
    for b in sm.get_matching_blocks():
        for k in range(b.size):
            times[b.a + k] = asr[b.b + k][1]
    k = 0
    for ci, c in enumerate(cues):
        n = sum(1 for _ in WORD.finditer(c[2]))
        ts = times[k:k + n]
        k += n
        start, end = c[0], c[1]
        # a match outside its own line is a wrong match
        ts = [t if t is not None and start - 400 <= t < end else None for t in ts]
        if not n or sum(t is not None for t in ts) < max(1, n // 2):
            continue  # the app estimates timing for this line
        ts = [None if t is None else min(max(t, start), end - 1) for t in ts]
        known = [(i, t) for i, t in enumerate(ts) if t is not None]
        anchors = [(-1, start)] + known + [(n, end)]
        for (i0, t0), (i1, t1) in zip(anchors, anchors[1:]):
            for i in range(i0 + 1, i1):
                ts[i] = round(t0 + (t1 - t0) * (i - i0) / (i1 - i0))
        for i in range(1, n):
            ts[i] = max(ts[i], ts[i - 1])
        c.append([t - start for t in ts])
    return cues


SENTENCE_END = re.compile(r"[.!?…»\"]$")
SPONSOR = re.compile(r"patreon|patrons|apoiaram|apoiam o|apoiar o projet|agradecer a[os]? |generosidade|obrigad[oa] a todos|este link|o meu canal|apoiar|nordvpn|italki|paypal|subscreve|subscribe|link na descrição|description", re.I)


def make_clips(cues, max_clips=4, min_ms=25_000, max_ms=60_000):
    """Cut 25-60 s clips that start and end on sentence boundaries, skipping intros and sponsor reads.
    Real YouTube Shorts almost never have human captions; clips of captioned videos keep accuracy."""
    candidates, i = [], 0
    intro_ms = 90_000 if cues[-1][1] > 360_000 else 20_000  # long videos open with greetings/thank-yous
    while i < len(cues):
        starts_sentence = i == 0 or SENTENCE_END.search(cues[i - 1][2])
        if cues[i][0] < intro_ms or not starts_sentence:
            i += 1
            continue
        j = i
        while j < len(cues) and cues[j][1] - cues[i][0] < max_ms:
            if cues[j][1] - cues[i][0] >= min_ms and SENTENCE_END.search(cues[j][2]):
                break
            j += 1
        if j < len(cues) and min_ms <= cues[j][1] - cues[i][0] <= max_ms and not any(SPONSOR.search(c[2]) for c in cues[i:j + 1]):
            candidates.append((cues[i][0], cues[j][1], cues[i][2]))
            i = j + 1
        else:
            i += 1
    step = max(1, len(candidates) // max_clips)
    return candidates[::step][:max_clips]


def thumb(vid, w=360):
    """Copy a shrunk TikTok thumbnail into the assets (~20 KB): its CDN URL expires within days."""
    src, dst = FILES.get(f"{vid}.jpg"), os.path.join(OUT, "thumbs", f"{vid}.jpg")
    if src and not os.path.exists(dst):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", src, "-vf", f"scale={w}:-2", "-q:v", "6", dst], check=False)
    return os.path.exists(dst)


videos, clips = [], []
for name in sorted(n for n in FILES if n.endswith(".info.json")):
    vid = name[: -len(".info.json")]
    info = json.load(open(FILES[name], encoding="utf-8"))
    tiktok = info.get("extractor_key") == "TikTok"
    channel = info.get("channel") or ""
    title = info.get("title") or ""
    creator = "tv" if info.get("channel_id") in TV else info.get("channel_id") in CREATORS or (tiktok and (info.get("uploader") or "").lower() in TIKTOK)
    if channel not in ALLOWED_CHANNELS and not creator:
        continue
    if creator and (info.get("duration") or 0) > 1800:
        continue  # long podcasts/streams: their subtitles would bloat the APK; Shorts and shorter videos cover them
    machine_ok = channel in AUTO_CHANNELS or creator
    if channel == "TEDx Talks" and not PT_TEDX.search(title):
        continue
    if BRAZIL.search(title):  # keep the feed strictly European Portuguese
        continue
    if not (info.get("language") or "pt").startswith("pt"):  # e.g. English talk with Portuguese translation subs
        continue
    if not tiktok and (not info.get("playable_in_embed", True) or info.get("is_live") or info.get("availability") not in (None, "public")):
        continue
    if tiktok and not thumb(vid):
        continue
    human = next((FILES[f] for lang in ("pt-PT", "pt") if (f := f"{vid}.{lang}.json3") in FILES), None)
    whisper, asr = FILES.get(f"{vid}.whisper.json"), FILES.get(f"{vid}.pt-orig.json3")
    if human:
        cues = cues_from_json3(human)
        timing = asr_words_json3(asr) if asr else [(w, ms) for c, ms in whisper_chunks(whisper) for w in WORD.findall(c)] if whisper else []
        if timing:
            align(cues, timing)
        captions = os.path.basename(human).split(".")[-2]
    elif machine_ok and whisper:
        cues, captions = cues_from_chunks(whisper_chunks(whisper)), "auto"
    elif machine_ok and asr:
        cues, captions = cues_from_json3(asr), "auto"
        align(cues, asr_words_json3(asr))  # same transcript, so this just attaches YouTube's word times
    else:
        continue  # no usable captions
    if len(cues) < 3:
        continue
    words = sum(len(c[2].split()) for c in cues)
    dur = int(info.get("duration") or 0)
    w, h = info.get("width") or 16, info.get("height") or 9
    is_short = "/shorts/" in (info.get("webpage_url") or "") or (dur <= 180 and h > w)
    json.dump(cues, open(os.path.join(OUT, "subs", f"{vid}.json"), "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    desc = (info.get("description") or "")[:400]
    if tiktok:  # TikTok "titles" are the caption cut at 70 chars; use its first sentence and drop hashtags
        title = re.sub(r"\s*#\S+", "", re.split(r"(?<=[.!?•])\s", info.get("description") or title)[0]).strip(" •") or title
    videos.append({
        "id": vid,
        "title": title,
        "channel": channel,
        "duration": dur,
        "short": is_short,
        "topics": topics_for(title, " ".join(info.get("tags") or []), desc, channel, creator),
        "captions": captions,
        "words": words,
        "wpm": round(words / max(dur / 60, 0.5)),
        "date": info.get("upload_date") or "",
        "views": info.get("view_count") or 0,
        **({"src": "tiktok", "user": info.get("uploader") or ""} if tiktok else {"cid": info.get("channel_id")}),
    })
    if not is_short:
        clips += [{"v": vid, "s": s, "e": e, "hook": hook} for s, e, hook in make_clips([c[:3] for c in cues])]

videos.sort(key=lambda v: v["date"], reverse=True)
json.dump({"language": "pt-PT", "videos": videos, "clips": clips}, open(os.path.join(OUT, "catalog.json"), "w", encoding="utf-8"),
          ensure_ascii=False, separators=(",", ":"))
print(f"{len(videos)} videos ({sum(v['short'] for v in videos)} shorts), {len(clips)} clips written to {OUT}")
