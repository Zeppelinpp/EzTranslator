#!/bin/bash
set -eo pipefail

cd "$(dirname "$0")/.."
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/eztranslator-tests.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

sources=()
while IFS= read -r -d '' source; do
  sources+=("$source")
done < <(find Sources Tests -type f -name '*.swift' ! -path 'Sources/main.swift' -print0)

swiftc -target "$(uname -m)-apple-macosx15.2" "${sources[@]}" -o "$BUILD_DIR/EzTranslatorTests"
"$BUILD_DIR/EzTranslatorTests"
