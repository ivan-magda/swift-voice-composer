#!/bin/sh
set -eu

here=$(CDPATH='' cd "$(dirname "$0")" && pwd)
root=$(CDPATH='' cd "$here/../.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/voice-composer-consumer.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

cp -R "$here/App" "$here/Dictation" "$here/Proofreading" "$here/project.yml" "$scratch/"
cd "$scratch"
VOICE_COMPOSER_PATH="$root" xcodegen generate --quiet

if [ "$#" -eq 0 ]; then
  set -- ios macos catalyst
fi

for platform in "$@"; do
  suffix=
  case "$platform" in
    ios) destination='generic/platform=iOS' ;;
    macos) suffix=Mac; destination='generic/platform=macOS' ;;
    catalyst) destination='generic/platform=macOS,variant=Mac Catalyst' ;;
    *) echo "Expected ios, macos or catalyst" >&2; exit 2 ;;
  esac

  # Keep panel modules out of the standalone app's search paths.
  for app in Consumer Dictation Proofreading; do
    scheme="$app$suffix"
    echo "Building $scheme for $destination"
    xcodebuild build -project Consumer.xcodeproj -scheme "$scheme" \
      -configuration Release -destination "$destination" -derivedDataPath "$scratch/$app-build" \
      CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=NO -quiet
  done
done
