#!/usr/bin/env python3
"""Build a compact offline pt->en dictionary limited to words that appear in the subtitles.

Source: Wiktionary via kaikki.org (CC BY-SA), https://kaikki.org/dictionary/Portuguese/
Usage: python3 -I tools/build_dictionary.py <kaikki-Portuguese.jsonl> <assets_dir>
Streams the 600 MB source line by line (low RAM). Writes <assets_dir>/dict.json:
  { word: { "i": ipa_pt_PT, "e": [ { "p": pos, "l": lemma|None, "g": [glosses], "t": [tags], "x": [pt, en] } ] } }
"""
import json, os, re, sys, glob

SRC, OUT = sys.argv[1], sys.argv[2]
TOKEN = re.compile(r"[A-Za-zÀ-ÖØ-öø-ÿ]+(?:-[A-Za-zÀ-ÖØ-öø-ÿ]+)*")
KEEP_TAGS = {"Portugal", "Brazil", "informal", "slang", "formal", "colloquial", "vulgar", "dated", "archaic",
             "figuratively", "derogatory", "plural", "feminine", "masculine", "transitive", "intransitive", "pronominal"}


def corpus_words():
    words = set()
    for p in glob.glob(os.path.join(OUT, "subs", "*.json")):
        for _, _, text, *_ in json.load(open(p, encoding="utf-8")):  # 4th element = word offsets
            for w in TOKEN.findall(text):
                words.add(w.lower())
                words.update(w.lower().split("-"))  # clitics: dá-me -> dá, me
    return words


def pt_ipa(sounds):
    ipas = [s for s in sounds or [] if "ipa" in s]
    for s in ipas:
        if "Portugal" in s.get("tags", []):
            return s["ipa"]
    return ipas[0]["ipa"] if ipas else None


def compact(entry):
    senses = []
    for s in entry.get("senses", []):
        glosses = s.get("glosses")
        if not glosses:
            continue
        lemma = (s.get("form_of") or s.get("alt_of") or [{}])[0].get("word")
        ex = next(([e["text"], e.get("english") or e.get("translation") or ""] for e in s.get("examples", [])
                   if e.get("text") and len(e["text"]) < 160), None)
        senses.append({"g": glosses[-1], "l": lemma, "t": [t for t in s.get("tags", []) if t in KEEP_TAGS], "x": ex})
    if not senses:
        return None
    out = {"p": entry.get("pos", ""), "g": [s["g"] for s in senses[:5]]}
    lemma = next((s["l"] for s in senses if s["l"]), None)
    if lemma:
        out["l"] = lemma
    tags = sorted({t for s in senses[:5] for t in s["t"]})
    if tags:
        out["t"] = tags
    ex = next((s["x"] for s in senses if s["x"]), None)
    if ex:
        out["x"] = ex
    return out


def scan(wanted, into):
    lemmas = set()
    with open(SRC, encoding="utf-8") as f:
        for line in f:
            # cheap prefilter before parsing JSON keeps this fast and low-memory
            # (nested objects also have "word" keys, so check every occurrence)
            if not any(w.lower() in wanted for w in re.findall(r'"word": "([^"]+)"', line)):
                continue
            e = json.loads(line)
            if e.get("lang_code") != "pt":
                continue
            c = compact(e)
            if not c:
                continue
            w = e["word"].lower()
            if w not in wanted:
                continue
            d = into.setdefault(w, {"e": []})
            ipa = pt_ipa(e.get("sounds"))
            if ipa and "i" not in d:
                d["i"] = ipa
            if len(d["e"]) < 4:
                d["e"].append(c)
            if c.get("l"):
                lemmas.add(c["l"].lower())
    return lemmas


words = corpus_words()
dic = {}
lemmas = scan(words, dic)
scan(lemmas - set(dic), dic)  # second pass: pull in lemma entries (falou -> falar)
json.dump(dic, open(os.path.join(OUT, "dict.json"), "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
missing = len(words - set(dic))
print(f"corpus {len(words)} words, dictionary {len(dic)} entries, {missing} corpus words without entry "
      f"({100 * (1 - missing / max(len(words), 1)):.1f}% coverage)")
