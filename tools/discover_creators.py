#!/usr/bin/env python3
"""Find European Portuguese (Portugal) YouTube creators and verify them from what they actually say.

Usage: python3 -I tools/discover_creators.py <raw_dir> <out_creators.txt> [seed_handles.txt]
  1. candidates = seed handles (one @handle per line) + channels found by Portugal-flavoured searches
  2. for each candidate, download YouTube's speech-recognition captions (pt-orig) of up to 3 recent
     videos into <raw_dir> (they double as content later) and score the dialect:
       Portugal:  progressive "estou a fazer", tu-forms, fixe/miúdo/telemóvel/autocarro/comboio/pequeno-almoço/gajo
       Brazil:    progressive "estou fazendo", né, galera, tô/tá + gerund, celular/ônibus/trem, cara/legal
  3. writes verified channels: "<channel_id>\t<name>\t<pt_score>:<br_score>" (sorted by score)
QUERIES=<file> replaces the built-in searches (tools/tv_queries.txt → tools/tv.txt: TV, dubbed cartoons, streamers).
Needs yt-dlp + node. Polite: one request at a time.
"""
import glob, json, os, re, subprocess, sys

RAW, OUT = sys.argv[1], sys.argv[2]
SEEDS = sys.argv[3] if len(sys.argv) > 3 else None
os.makedirs(RAW, exist_ok=True)
YT = ["yt-dlp", "--js-runtimes", "node", "--ignore-errors", "--sleep-requests", "0.5"]

QUERIES = """vlog Lisboa|vlog Porto|vlog Braga|vlog Coimbra|vlog Algarve|Açores vlog|Madeira vlog|podcast português entrevista|
humor português|stand-up comedy Portugal|comédia tuga|youtuber tuga|tuga reage|partidas tugas|receitas portuguesas fáceis|
cozinha portuguesa receita|pastel de nata receita|bacalhau receita|futebol português análise|Liga Portugal comentário|
review tecnologia português de portugal|unboxing tuga|gaming tuga|minecraft tuga|fortnite tuga|fifa tuga|GTA tuga|
viajar em Portugal vlog|um dia na minha vida Portugal|rotina da manhã Portugal|maquilhagem tutorial tuga|moda Portugal haul|
notícias Portugal explicadas|política portuguesa comentário|economia Portugal explicada|finanças pessoais Portugal|
investir em Portugal|imobiliário Portugal casa|renovar casa Portugal|bricolage tuga|carros review Portugal|motas Portugal vlog|
pesca Portugal|agricultura Portugal quinta|ciência explicada português|história de Portugal documentário|
estudar em Portugal universidade vlog|emigrante português vlog|treino ginásio Portugal|corrida maratona Portugal|
livros recomendações português|cinema crítica português|séries críticas tuga|música portuguesa entrevista|rap tuga entrevista|
mãe vlog Portugal|família vlog Portugal|animais Portugal veterinário|surf Portugal vlog|caminhada Portugal trilho|
cozinhar tuga|mukbang tuga|desafio tuga|curiosidades tuga|true crime Portugal|psicologia português de portugal|
saúde médico Portugal explica|advogado explica Portugal|professor explica Portugal|empreendedorismo Portugal""".replace("\n", "").split("|")
if os.environ.get("QUERIES"):  # another search list, e.g. tools/tv_queries.txt (one query per line)
    QUERIES = [q for q in open(os.environ["QUERIES"], encoding="utf-8").read().splitlines() if q.strip() and not q.startswith("#")]

PT = [r"\b(estou|estás|está|estamos|estão|estava|estavas|estavam|esteve|ando|andas|anda|andamos|andam|continua|fico|fica|ficamos)\s+a\s+[a-zà-ú]+(ar|er|ir|or)\b",
      r"\b(fixe|fixes|miúd[oa]s?|rapariga|raparigas|telemóve[il]s?|autocarro|comboio|pequeno-almoço|gajo|gaja|gajos|bué|giro|gira|porreiro|chávena|frigorífico|casa de banho|sumo|propinas)\b",
      r"\b(tu|contigo|teu|tua|tens|estás|vais|queres|podes|sabes|fizeste|disseste)\b"]
# Only words Portugal doesn't use: "cara", "legal", "valeu", "você"... are everyday European Portuguese too.
BR = [r"\b(estou|está|estamos|estão|estava|estavam|tô|tá|tava)\s+[a-zà-ú]+ndo\b",
      r"\b(né|galera|celular|ônibus|onibus|moleque|bacana|tipo assim|garoto|garota|banheiro|café da manhã|geladeira|xícara|cê)\b"]
WEIGHTS = [3, 2, 1]


def score(text):
    t = text.lower()
    pt = sum(w * len(re.findall(rx, t)) for rx, w in zip(PT, WEIGHTS))  # zip stops at BR's 2 patterns below
    br = sum(w * len(re.findall(rx, t)) for rx, w in zip(BR, WEIGHTS))
    return pt, br


def run(args):
    return subprocess.run(YT + args, capture_output=True, text=True, timeout=600).stdout


def asr_text(path):
    d = json.load(open(path, encoding="utf-8"))
    return " ".join(s.get("utf8", "") for e in d.get("events", []) for s in e.get("segs") or [])


cands = {}  # channel url -> label
CACHE = OUT + ".cands"
if os.path.exists(CACHE):
    cands = json.load(open(CACHE, encoding="utf-8"))
elif SEEDS:
    for l in open(SEEDS, encoding="utf-8"):
        h = l.strip()
        if h and not h.startswith("#"):
            cands[f"https://www.youtube.com/{h}"] = h
for q in [] if os.path.exists(CACHE) else QUERIES:
    for line in run(["--flat-playlist", "--print", "%(channel_id)s\t%(channel)s", f"ytsearch25:{q.strip()}"]).splitlines():
        cid, _, name = line.partition("\t")
        if cid.startswith("UC"):
            cands.setdefault(f"https://www.youtube.com/channel/{cid}", name)
json.dump(cands, open(CACHE, "w", encoding="utf-8"), ensure_ascii=False)
print(f"{len(cands)} candidates", flush=True)

def judge(ids):
    pt = br = 0
    cid = name = ""
    langs = set()
    for vid in ids:
        info_p, sub_p = os.path.join(RAW, f"{vid}.info.json"), os.path.join(RAW, f"{vid}.pt-orig.json3")
        if os.path.exists(info_p):
            info = json.load(open(info_p, encoding="utf-8"))
            cid, name = info.get("channel_id") or cid, info.get("channel") or name
            langs.add((info.get("language") or "?")[:5])
        if os.path.exists(sub_p):
            a, b = score(asr_text(sub_p))
            pt, br = pt + a, br + b
    return cid, name, pt, br, langs


def fetch(vid):
    if not os.path.exists(os.path.join(RAW, f"{vid}.info.json")):
        run(["--skip-download", "--write-info-json", "--no-write-playlist-metafiles", "--write-auto-subs", "--sub-langs", "pt-orig",
             "--sub-format", "json3", "-o", os.path.join(RAW, "%(id)s.%(ext)s"), "--", vid])


done = {}  # url -> video ids judged
if os.path.exists(OUT + ".all"):  # resumable
    for l in open(OUT + ".all", encoding="utf-8"):
        url, _, ids = l.rstrip("\n").partition("\t")
        done[url] = ids.split()
log = open(OUT + ".all", "a", encoding="utf-8")
for url, label in cands.items():
    if url in done:
        continue
    ids = run(["--flat-playlist", "--playlist-end", "8", "--match-filter", "duration>90", "--print", "id", url + "/videos"]).split()[:3]
    if ids:  # one video first; Brazilian/foreign channels stop here
        fetch(ids[0])
        cid, name, pt, br, langs = judge(ids[:1])
        if pt >= 3 and pt >= 2 * br:
            for vid in ids[1:]:
                fetch(vid)
        else:
            ids = ids[:1]
    log.write(url + "\t" + " ".join(ids) + "\n")
    log.flush()
    done[url] = ids
    cid, name, pt, br, langs = judge(ids)
    print(f"{cid}\t{name}\t{pt}\t{br}\t{','.join(sorted(langs))}", flush=True)

# verified: clearly more Portugal than Brazil markers over 2+ videos, audio not declared non-Portuguese
ok = {}
for url, ids in done.items():
    cid, name, pt, br, langs = judge(ids)
    if cid and len(ids) >= 2 and pt >= 8 and pt >= 3 * br and all(l == "?" or l.startswith("pt") for l in langs):
        ok[cid] = (name, pt, br)
with open(OUT, "w", encoding="utf-8") as f:
    for cid, (name, pt, br) in sorted(ok.items(), key=lambda kv: -kv[1][1]):
        f.write(f"{cid}\t{name}\t{pt}:{br}\n")
print(f"{len(ok)} verified European Portuguese channels -> {OUT}")
