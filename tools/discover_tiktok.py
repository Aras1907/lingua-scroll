#!/usr/bin/env python3
"""Find the TikTok accounts of verified European Portuguese YouTube creators, then confirm them from their speech.

  find <work_dir> < tools/creators.txt
      For each channel: its YouTube @handle (and name without spaces) → TikTok's public creator embed. Kept only when
      the TikTok account's display name matches the YouTube channel's (handles are first-come, so a same-named stranger
      is skipped). Writes <work_dir>/tiktok_cands.tsv ("handle\\tyoutube name\\tchannel id\\tvideo ids") and
      <work_dir>/tiktok_urls.txt (up to PER videos each) for tools/transcribe.sh.
  verify <raw_dir> <work_dir>/tiktok_cands.tsv > tools/tiktok.txt
      Scores the Whisper transcripts per account (tools/dialect.py) and drops clearly Brazilian ones.
      Output: "handle\\tname\\tpt:br"; build_catalog.py allows these TikTok accounts like creators.
Polite: one request at a time, ~1 per second; resumable (find caches every lookup).
"""
import json, os, re, sys, time, unicodedata, urllib.error, urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script dir off the path
from dialect import score  # noqa: E402

UA = "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36"
PER = int(os.environ.get("PER", "6"))
HANDLE = re.compile(r"^[a-z0-9._]{2,24}$")


def get(url, data=None, tries=4):
    for i in range(tries):
        try:
            return _get(url, data)
        except urllib.error.HTTPError as e:
            if e.code != 429 or i == tries - 1:
                raise
            time.sleep(60 * (i + 1))  # rate limited: back off


def _get(url, data=None):
    req = urllib.request.Request(url, data=data, headers={"User-Agent": UA, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read().decode("utf-8", "replace")


def youtube_handle(cid):
    body = {"context": {"client": {"clientName": "WEB", "clientVersion": "2.20241201.00.00", "hl": "pt-PT", "gl": "PT"}}, "browseId": cid}
    d = json.loads(get("https://www.youtube.com/youtubei/v1/browse?prettyPrint=false", json.dumps(body).encode()))
    url = (d.get("metadata", {}).get("channelMetadataRenderer", {}).get("vanityChannelUrl") or "")
    return url.rsplit("/@", 1)[1].lower() if "/@" in url else None


def tiktok(handle):
    """(nickname, [video ids]) from the public embed, or None when the account doesn't exist."""
    try:
        html = get(f"https://www.tiktok.com/embed/@{handle}")
    except urllib.error.HTTPError as e:
        if e.code in (400, 404):  # no such account
            return None
        raise
    m = re.search(r'<script id="__FRONTITY_CONNECT_STATE__"[^>]*>(.*?)</script>', html, re.S)
    if not m:
        return None

    def find(o):
        if isinstance(o, dict):
            if isinstance(o.get("userInfo"), dict) and isinstance(o.get("videoList"), list):
                return o
            o = list(o.values())
        if isinstance(o, list):
            for v in o:
                if (r := find(v)) is not None:
                    return r
        return None

    d = find(json.loads(m.group(1)))
    if not d:
        return None
    ids = [v["id"] for v in d["videoList"] if isinstance(v, dict) and re.fullmatch(r"\d{5,25}", str(v.get("id", ""))) and not v.get("privateItem")]
    return d["userInfo"].get("nickname") or "", ids


def norm(s):
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]", "", s)


def same_name(a, b):
    a, b = norm(a), norm(b)
    return len(a) >= 3 and len(b) >= 3 and (a == b or (min(len(a), len(b)) >= 5 and (a in b or b in a)))


def find_cmd(work):
    cache_p = os.path.join(work, "tiktok_cache.json")
    cache = json.load(open(cache_p, encoding="utf-8")) if os.path.exists(cache_p) else {}
    out = {}
    for line in sys.stdin:
        parts = line.rstrip("\n").split("\t")
        if not parts[0].startswith("UC") or len(parts) < 2:
            continue
        cid, name = parts[0], parts[1].strip()
        if cid not in cache:
            try:
                cache[cid] = youtube_handle(cid)
            except Exception as e:  # noqa: BLE001
                print("yt", cid, e, file=sys.stderr)
                continue
            time.sleep(1)
        for h in dict.fromkeys(x for x in (cache[cid], norm(name)) if x and HANDLE.match(x)):
            key = "tt:" + h
            if key not in cache:
                try:
                    cache[key] = tiktok(h)
                except Exception as e:  # noqa: BLE001
                    print("tt", h, e, file=sys.stderr)
                    continue
                time.sleep(3)
                json.dump(cache, open(cache_p, "w", encoding="utf-8"))
            r = cache[key]
            if r and r[1] and same_name(r[0], name):
                out[h] = (name, cid, r[1][:PER])
                print(f"@{h}\t{name}\t{len(r[1])} videos", flush=True)
                break
    json.dump(cache, open(cache_p, "w", encoding="utf-8"))
    with open(os.path.join(work, "tiktok_cands.tsv"), "w", encoding="utf-8") as f, open(os.path.join(work, "tiktok_urls.txt"), "w") as u:
        for h, (name, cid, ids) in out.items():
            f.write(f"{h}\t{name}\t{cid}\t{' '.join(ids)}\n")
            u.writelines(f"https://www.tiktok.com/@{h}/video/{i}\n" for i in ids)
    print(f"{len(out)} TikTok accounts", file=sys.stderr)


def verify_cmd(raw, cands):
    for line in open(cands, encoding="utf-8"):
        h, name, _cid, ids = line.rstrip("\n").split("\t")
        texts = []
        for i in ids.split():
            p = os.path.join(raw, f"{i}.whisper.json")
            if os.path.exists(p):
                texts += [s.get("text", "") for s in json.load(open(p, encoding="utf-8")).get("transcription", [])]
        if not texts:
            continue
        pt, br = score(" ".join(texts))
        # identity comes from the verified YouTube channel; this only drops accounts that clearly speak Brazilian
        if br >= 3 and br * 2 > pt:
            print(f"skip @{h}: {pt}:{br}", file=sys.stderr)
            continue
        print(f"{h}\t{name}\t{pt}:{br}")


if __name__ == "__main__":
    assert same_name("Wuant", "wuant") and same_name("Luxy Sessions", "luxysessions") and not same_name("Ana", "Joana Silva")
    if sys.argv[1:2] == ["find"]:
        find_cmd(sys.argv[2])
    elif sys.argv[1:2] == ["verify"]:
        verify_cmd(sys.argv[2], sys.argv[3])
    else:
        sys.exit(__doc__)
