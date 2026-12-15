#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export MIX_ENV=prod
mix deps.get --only prod --check-locked
mix release --overwrite
out="$PWD/_build/package"
rm -rf "$out"
mkdir -p "$out/bin"
cp -R _build/prod/rel/hushbeam "$out/runtime"
cp -R adapters "$out/"
cp bin/profile.mjs "$out/bin/"
cp packaging/hushbeam "$out/"
ls -1 "$out/runtime/releases" | grep '^[0-9]*\.[0-9]*\.[0-9]*$' > "$out/VERSION"
case $(uname -m) in arm64|aarch64) arch=arm64 ;; x86_64) arch=x64 ;; esac
os=$(uname -s | tr '[:upper:]' '[:lower:]')
export COPYFILE_DISABLE=1
tar -C "$out" -czf "_build/hushbeam-$os-$arch.tar.gz" hushbeam runtime adapters bin VERSION
