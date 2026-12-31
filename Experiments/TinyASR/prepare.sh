#!/bin/sh
set -eu
cd "$(dirname "$0")"

wrapper=Vendor/TinyASRSwift
revision=706a0c8591e524e80a542babc6b07658ccfcd8cb
models=https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models

mkdir -p Vendor Assets/models
scratch=$(mktemp -d Vendor/.prepare.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

if [ ! -e "$wrapper" ]; then
  git init -q "$scratch/wrapper"
  git -C "$scratch/wrapper" fetch --depth=1 https://github.com/cayde-6/TinyASRSwift.git "$revision"
  git -C "$scratch/wrapper" checkout --quiet --detach "$revision"
  mv "$scratch/wrapper" "$wrapper"
fi

if [ "$(git -C "$wrapper" rev-parse HEAD)" != "$revision" ] || ! git -C "$wrapper" diff --quiet HEAD; then
  echo "Expected a clean checkout of $revision at $wrapper. Move it aside and retry." >&2
  exit 1
fi

verify() {
  printf '%s  %s\n' "$1" "$2" | shasum -a 256 -c -
}

# Check cached weights uncompressed and new downloads against their Git LFS object IDs.
model() {
  name=$1
  target="Assets/models/$name"
  if [ -f "$target" ] && verify "$3" "$target" >/dev/null 2>&1; then
    return
  fi

  curl -fLSs --retry 2 "$models/$name.gz" -o "$scratch/$name.gz"
  verify "$2" "$scratch/$name.gz"
  gzip -dc "$scratch/$name.gz" > "$scratch/$name"
  mv "$scratch/$name" "$target"
}

model en-ru-uk.tzf \
  5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53 \
  78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69
model silero_vad.onnx \
  4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13 \
  f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31
model tinylid.bin \
  40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876 \
  fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc
