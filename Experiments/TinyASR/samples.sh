#!/bin/sh
# Generate short smoke fixtures. Replace them with recorded speech for measurements.
set -eu
cd "$(dirname "$0")"
mkdir -p Assets/clips
scratch=$(mktemp -d "${TMPDIR:-/tmp}/tiny-replay.XXXXXX")
trap 'rm -rf "$scratch"' EXIT

clip() {
  if [ -e "Assets/clips/$1.wav" ] || [ -e "Assets/clips/$1.txt" ]; then
    echo "Skipping $1 (already present)"
    return
  fi

  say -v "$2" -o "$scratch/$1.aiff" "$3"
  ffmpeg -v error -i "$scratch/$1.aiff" -ar 24000 -ac 1 \
    -af 'areverse,silenceremove=start_periods=1:start_threshold=-50dB,areverse' \
    "$scratch/$1.wav"
  printf '%s\n' "$3" > "$scratch/$1.txt"
  mv -n "$scratch/$1.wav" "$scratch/$1.txt" Assets/clips/
}

clip ru-message Milena 'Мы встречаемся в субботу в семь часов.'
clip ru-name Milena 'Завтра позвони Александру.'
clip ru-mixed Milena 'Открой новый проект в Xcode и проверь GitHub.'
clip en-route Samantha 'Please send me the updated schedule tomorrow.'
clip en-long Samantha 'I need to check the train schedule before leaving the office tonight.'
