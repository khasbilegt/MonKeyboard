#!/bin/bash
# Fetch the speech recogniser for voice typing into SharedData/Voice: tinyasr's
# WebAssembly build and its Mongolian model (Apache-2.0), and Silero VAD (MIT).
# 45 MB unpacked, so they are not in the repository. Without them the app builds
# and works as usual, with no microphone key.
set -euo pipefail
commit=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
base="https://raw.githubusercontent.com/dkaraush/tinyasr/$commit"
silero="https://raw.githubusercontent.com/snakers4/silero-vad/63d4a2a7bfce8cd9bb39ed8fa0afcb5236d73e01"
root="$(cd "$(dirname "$0")/../.." && pwd)"
target="$root/Packages/MonKeyboardKit/SharedData/Voice"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fetch() { # address, sha256, file name if not the address's own
  local file="$work/${3:-$(basename "$1")}"
  curl -fsSL --retry 3 -o "$file" "$1"
  echo "$2  $file" | shasum -a 256 -c - > /dev/null || { echo "$1: wrong checksum" >&2; exit 1; }
}
fetch "$base/models/mn.tzf.gz" 4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295
fetch "$base/models/silero_vad.onnx.gz" 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13
fetch "$base/web/tinyasr.wasm" feaf674f85b66ff80243397f3c10f103d5eef92ffae277490601ea45af2eb0e7
fetch "$base/web/tinyasr-relaxed.wasm" 02f5b68c069a71596817992adfdfeb1657e979b39fdb9463c48ecbef7acf1e1d
# Their licences ship with them; the app shows both (AboutView.swift).
fetch "$base/LICENSE" cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30 tinyasr-LICENSE.txt
fetch "$silero/LICENSE" 2e63e9a38b6e8fc0c7bc37ce174caca1862870856c6daf5697cfb785e925520b silero-vad-LICENSE.txt

gunzip "$work"/*.gz
mkdir -p "$target"
mv "$work"/* "$target/"
ls -lh "$target"
