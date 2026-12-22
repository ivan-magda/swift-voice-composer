#!/bin/sh
set -eu

here=$(CDPATH= cd "$(dirname "$0")" && pwd)
root=$(CDPATH= cd "$here/../.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/voice-composer-consumer.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

cp -R "$here/App" "$here/project.yml" "$scratch/"
cd "$scratch"
VOICE_COMPOSER_PATH="$root" xcodegen generate --quiet

if [ "$#" -eq 0 ]; then
  set -- ios macos catalyst
fi

for platform in "$@"; do
  scheme=Consumer
  case "$platform" in
    ios) destination='generic/platform=iOS' ;;
    macos) scheme=ConsumerMac; destination='generic/platform=macOS' ;;
    catalyst) destination='generic/platform=macOS,variant=Mac Catalyst' ;;
    *) echo "Expected ios, macos or catalyst" >&2; exit 2 ;;
  esac

  echo "Building $scheme for $destination"
  xcodebuild build -project Consumer.xcodeproj -scheme "$scheme" \
    -configuration Release -destination "$destination" -derivedDataPath "$scratch/build" \
    CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=NO -quiet
done
