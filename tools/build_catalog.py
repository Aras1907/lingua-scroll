#!/usr/bin/env python3
"""Turn yt-dlp output (info.json + pt captions in json3) into app assets.

Usage: python3 -I tools/build_catalog.py <raw_dir> [<auto_raw_dir>] <assets_dir>
Writes <assets_dir>/catalog.json and <assets_dir>/subs/<id>.json ([[startMs, endMs, text], ...]).
Human captions (pt-PT/pt) always win. YouTube auto-captions (pt-orig, from <auto_raw_dir>) are only
used for AUTO_CHANNELS and are marked "captions": "auto" so the app can label and filter them.
"""
import json, os, re, sys, glob

RAWS, OUT = sys.argv[1:-1], sys.argv[-1]
os.makedirs(os.path.join(OUT, "subs"), exist_ok=True)

AUTO_CHANNELS = {"Practice Portuguese", "Portuguese Lab", "Portuguese With Leo"}  # all European Portuguese teachers
ALLOWED_CHANNELS = {"Portuguese With Leo", "Practice Portuguese", "Portuguese Lab", "TEDx Talks"}
# Only TEDx events held in Portugal (TEDxPorto must not match TEDxPortoAlegre, which is Brazilian).
PT_TEDX = re.compile(r"TEDx(" + "|".join([
    "Lisboa", "Porto", "Coimbra", "Braga", "Aveiro", "UMinho", "Faro", "Oporto", "FCTUNL", "ISTAlameda", "Sintra", "Cascais",
    "Viseu", "Leiria", "[EÉ]vora", "Set[uú]bal", "Funchal", "Madeira", "A[cç]ores", "Guimar[aã]es", "Matosinhos", "Algarve",
    "ISCTEIUL", "ULisboa", "UPorto", "NovaSBE", "Bel[eé]m", "Almada", "Oeiras", "Covilh[aã]", "Espinho", "PontaDelgada",
    "VianadoCastelo", "Bragan[cç]a", "CasteloBranco", "Tomar", "Santar[eé]m", "Portim[aã]o", "Amadora", "Carcavelos", "NSE",
    "IPLeiria", "UAlg", "UBI", "UTAD", "ESELx", "IPCA"]) + r")\b", re.I)
BRAZIL = re.compile(r"\b(brasil|brazil|brasileir[oa]s?|brazilian)\b", re.I)

# keyword -> topic. First matches win; every video gets at least one topic.
TOPICS = [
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
    ("Learning tips", r"aprender|learn|estudar|study|flashcard|método|method|dicas|tips|fluent|fluente|exame|exam|teste|test|nível|level|a1|a2|b1|b2|c1"),
]
TOPIC_RX = [(t, re.compile(rx, re.I)) for t, rx in TOPICS]


def topics_for(title, tags, desc, channel):
    # title and tags first; boilerplate channel descriptions would tag everything the same
    found = next((f for text in (title, tags, desc) if (f := [t for t, rx in TOPIC_RX if rx.search(text)])), [])
    if channel == "TEDx Talks":
        found.append("Talks")
    return found[:4] or ["Culture"]


CREDITS = re.compile(r"^(Transcrição|Tradução|Revisão|Revisora?|Legendagem|Legendas)\s*:", re.I)


def cues_from_json3(path):
    data = json.load(open(path, encoding="utf-8"))
    cues = []
    for ev in data.get("events", []):
        segs = ev.get("segs")
        if not segs or "tStartMs" not in ev:
            continue
        text = re.sub(r"\s+", " ", "".join(s.get("utf8", "") for s in segs)).strip()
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


videos, clips = [], []
seen = set()
for RAW, info_path in [(r, p) for r in RAWS for p in sorted(glob.glob(os.path.join(r, "*.info.json")))]:
    vid = os.path.basename(info_path)[: -len(".info.json")]
    if vid in seen:  # first raw dir (human captions) wins
        continue
    info = json.load(open(info_path, encoding="utf-8"))
    channel = info.get("channel") or ""
    title = info.get("title") or ""
    if channel not in ALLOWED_CHANNELS:
        continue
    if channel == "TEDx Talks" and not PT_TEDX.search(title):
        continue
    if BRAZIL.search(title):  # keep the feed strictly European Portuguese
        continue
    if not (info.get("language") or "pt").startswith("pt"):  # e.g. English talk with Portuguese translation subs
        continue
    if not info.get("playable_in_embed", True) or info.get("is_live") or info.get("availability") not in (None, "public"):
        continue
    langs = ("pt-PT", "pt") + (("pt-orig",) if channel in AUTO_CHANNELS else ())
    subs = [p for lang in langs for p in [os.path.join(RAW, f"{vid}.{lang}.json3")] if os.path.exists(p)]
    if not subs:
        continue  # no usable captions
    cues = cues_from_json3(subs[0])
    if len(cues) < 3:
        continue
    words = sum(len(c[2].split()) for c in cues)
    dur = int(info.get("duration") or 0)
    w, h = info.get("width") or 16, info.get("height") or 9
    is_short = "/shorts/" in (info.get("webpage_url") or "") or (dur <= 180 and h > w)
    json.dump(cues, open(os.path.join(OUT, "subs", f"{vid}.json"), "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    seen.add(vid)
    desc = (info.get("description") or "")[:400]
    videos.append({
        "id": vid,
        "title": title,
        "channel": channel,
        "duration": dur,
        "short": is_short,
        "topics": topics_for(title, " ".join(info.get("tags") or []), desc, channel),
        "captions": "auto" if subs[0].endswith(".pt-orig.json3") else os.path.basename(subs[0]).split(".")[-2],
        "words": words,
        "wpm": round(words / max(dur / 60, 0.5)),
        "date": info.get("upload_date") or "",
        "views": info.get("view_count") or 0,
    })
    if not is_short:
        clips += [{"v": vid, "s": s, "e": e, "hook": hook} for s, e, hook in make_clips(cues)]

videos.sort(key=lambda v: v["date"], reverse=True)
json.dump({"language": "pt-PT", "videos": videos, "clips": clips}, open(os.path.join(OUT, "catalog.json"), "w", encoding="utf-8"),
          ensure_ascii=False, separators=(",", ":"))
print(f"{len(videos)} videos ({sum(v['short'] for v in videos)} shorts), {len(clips)} clips written to {OUT}")
