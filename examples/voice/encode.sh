#!/usr/bin/env bash
set -euo pipefail
d=${1:?provide the frame and audio folder}
ffmpeg -loglevel error -y -framerate 24 -i "$d/frames/%04d.ppm" -i "$d/budget.wav" \
  -t 3 -c:v libx264 -crf 13 -pix_fmt yuv420p -c:a aac -b:a 160k \
  -movie_timescale 48000 -movflags +faststart "$d/corin.mp4"
ffmpeg -loglevel error -y -i "$d/corin.mp4" \
  -vf "select='eq(n,0)+eq(n,2)+eq(n,5)+eq(n,10)+eq(n,12)+eq(n,16)+eq(n,43)+eq(n,53)+eq(n,71)',scale=432:180,tile=3x3" \
  -frames:v 1 "$d/review.png"
python3 -B tests/voice/measure.py "$d" --movie
