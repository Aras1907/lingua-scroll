#!/bin/bash
# Transcribes videos with whisper.cpp (free, local, GPU via Vulkan) into <raw_dir>/<id>.whisper.json
# with DTW word timestamps. Audio is deleted right after each video.
# Usage: tools/transcribe.sh <raw_dir> < urls.txt        (one YouTube/TikTok URL per line)
# Env: WHISPER (whisper.cpp dir), MODEL (default large-v3 q5_0), GGML_VK_VISIBLE_DEVICES (pick the GPU).
set -u
RAW=${1:?raw dir}; mkdir -p "$RAW"
WHISPER=${WHISPER:-$HOME/development/tools/whisper.cpp}
MODELS=${MODELS:-$HOME/development/tools/models}
MODEL=${MODEL:-$MODELS/ggml-large-v3-q5_0.bin}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
while read -r url; do
  [ -z "$url" ] && continue
  id=$(yt-dlp --js-runtimes node --print id --skip-download -- "$url" 2>/dev/null) || continue
  [ -s "$RAW/$id.whisper.json" ] && continue
  echo "== $id"
  # info.json too: TikTok items have no YouTube metadata yet
  yt-dlp -q --js-runtimes node --no-overwrites --write-info-json --no-write-playlist-metafiles -o "$RAW/%(id)s.%(ext)s" \
    --skip-download -- "$url" 2>/dev/null
  yt-dlp -q --js-runtimes node -f 'ba/b' -x --audio-format wav --postprocessor-args "ExtractAudio:-ar 16000 -ac 1" \
    -o "$TMP/a.%(ext)s" -- "$url" 2>/dev/null || { echo "   audio failed"; continue; }
  # VAD + no text context: stops Whisper's repetition/hallucination loops; DTW gives word-level timing.
  nice "$WHISPER/build/bin/whisper-cli" -m "$MODEL" -l pt -f "$TMP/a.wav" -np -nfa \
    --vad -vm "$MODELS/ggml-silero-v5.1.2.bin" -vp 200 -vt 0.4 -mc 0 -dtw large.v3 \
    -ojf -of "$TMP/out" >/dev/null 2>&1 && mv "$TMP/out.json" "$RAW/$id.whisper.json" || echo "   whisper failed"
  rm -f "$TMP"/a.*
  sleep 1
done
