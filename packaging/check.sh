#!/bin/sh
set -eu
cli=$1
base=$(mktemp -d)
export HUSHBEAM_HOME="$base/private hub" HUSHBEAM_PORT=15418
trap '"$cli" stop || true; rm -rf "$base"' EXIT
"$cli" version
"$cli" start || { tail -50 "$HUSHBEAM_HOME/hub.log"; exit 1; }
"$cli" status | grep 15418
curl -fsS http://127.0.0.1:15418/ | grep -q Hushbeam
"$cli" bridge pi call '{"op":"send","to":"omp","text":"hello from pi"}'
"$cli" bridge omp call '{"op":"inbox"}' | grep 'hello from pi'
"$cli" profile pi | grep 'bridge.mjs'
for name in pi omp; do
  cat > "$base/$name" <<'SCRIPT'
#!/bin/sh
set -eu
test "$1" = -e
test -f "$2"
test -f "$HUSHBEAM_TOKEN_FILE"
test "$3" = --help
SCRIPT
  chmod +x "$base/$name"
  PATH="$base:$PATH" "$cli" "$name" --help
done
key=$("$cli" token)
test -n "$key"
"$cli" restart
test "$key" = "$("$cli" token)"
"$cli" bridge omp call '{"op":"inbox"}' | grep 'hello from pi'
"$cli" stop
if "$cli" status 2>/dev/null; then exit 1; fi
