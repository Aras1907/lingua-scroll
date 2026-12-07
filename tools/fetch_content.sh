#!/bin/bash
# Downloads metadata + HUMAN-made Portuguese captions (never auto-captions) for every source.
# Usage: tools/fetch_content.sh <raw_dir> [only-sources-matching-regex]   (needs yt-dlp + node; polite rate, low RAM)
set -u
RAW=${1:?raw dir}; mkdir -p "$RAW"
grep -vE '^\s*(#|$)' "$(dirname "$0")/sources.txt" | grep -E "${2:-.}" | while read -r url n; do
  echo "== $url"
  # search sources: skip results whose title doesn't name the event, before fetching their pages
  MF=(); [[ $url =~ search_query=(TEDx[^&]*) ]] && MF=(--match-filter "title~='(?i)${BASH_REMATCH[1]}'")
  yt-dlp "${MF[@]}" --js-runtimes node --skip-download --write-info-json --no-write-playlist-metafiles \
    --write-subs --sub-langs "pt-PT,pt" --sub-format json3 \
    --playlist-end "$n" --sleep-requests 0.5 --ignore-errors --no-overwrites \
    --download-archive "$RAW/archive.txt" -o "$RAW/%(id)s.%(ext)s" "$url" 2>&1 | grep -E "ERROR|Writing video subtitles" || true
done
