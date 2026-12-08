#!/bin/bash
# Downloads metadata + HUMAN-made Portuguese captions for every source, plus YouTube's ASR track (pt-orig)
# whose per-word times give the human text its word-by-word sync. With AUTO=1: auto-captions only.
# Usage: tools/fetch_content.sh <raw_dir> [only-sources-matching-regex]   (needs yt-dlp + node; polite rate, low RAM)
# AUTO=1 tools/fetch_content.sh <raw_dir>: reads sources_auto.txt and fetches YouTube's automatic (pt-orig) captions.
set -u
RAW=${1:?raw dir}; mkdir -p "$RAW"
if [ "${AUTO:-0}" = 1 ]; then SRC=sources_auto.txt; SUBS=(--write-auto-subs --sub-langs pt-orig); else SRC=sources.txt; SUBS=(--write-subs --write-auto-subs --sub-langs "pt-PT,pt,pt-orig"); fi  # pt-orig: word timing only
grep -vE '^\s*(#|$)' "$(dirname "$0")/$SRC" | grep -E "${2:-.}" | while read -r url n; do
  echo "== $url"
  # search sources: skip results whose title doesn't name the event, before fetching their pages
  MF=(); [[ $url =~ search_query=(TEDx[^&]*) ]] && MF=(--match-filter "title~='(?i)${BASH_REMATCH[1]}'")
  yt-dlp "${MF[@]}" --js-runtimes node --skip-download --write-info-json --no-write-playlist-metafiles \
    "${SUBS[@]}" --sub-format json3 \
    --playlist-end "$n" --sleep-requests 0.5 --ignore-errors --no-overwrites \
    --download-archive "$RAW/archive.txt" -o "$RAW/%(id)s.%(ext)s" "$url" 2>&1 | grep -E "ERROR|Writing video subtitles" || true
done
