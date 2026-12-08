#!/usr/bin/env bash
# More content per verified creator: recent videos (1–20 min) and Shorts, with YouTube's speech-recognition
# captions (pt-orig, word-timed json3). Usage: tools/fetch_creators.sh <raw_dir> [videos] [shorts] < creators.txt
# (lines "UC…<tab>name<tab>score"; tools/creators.txt or tools/tv.txt). Skips files that exist; ~1 req/s.
set -euo pipefail
RAW=$1; NV=${2:-6}; NS=${3:-4}
mkdir -p "$RAW"
YT=(yt-dlp --js-runtimes node --ignore-errors --no-overwrites --skip-download --write-info-json --write-auto-subs
    --sub-langs pt-orig --sub-format json3 --sleep-requests 0.5 -o "$RAW/%(id)s.%(ext)s")
while IFS=$'\t' read -r cid _; do
  [[ $cid =~ ^UC[A-Za-z0-9_-]{22}$ ]] || continue
  "${YT[@]}" --playlist-items "1-$((NV + 4))" --max-downloads "$NV" --match-filter "duration>=60 & duration<=1200 & !is_live" \
    -- "https://www.youtube.com/channel/$cid/videos" >/dev/null 2>&1 || true
  "${YT[@]}" --playlist-items "1-$NS" -- "https://www.youtube.com/channel/$cid/shorts" >/dev/null 2>&1 || true
  echo "$cid $(ls "$RAW" | wc -l)"
done
