#!/bin/sh
# Download and verify a native release. No sudo, package manager or shell edits.
set -eu

install_hushbeam() (
  umask 077
  version=0.2.0
  base="https://github.com/toradle/hushbeam/releases/download/v$version"
  prefix=${HUSHBEAM_PREFIX:-$HOME/.local}
  bin=$prefix/bin
  store=$prefix/share/hushbeam
  target=$store/$version
  fail() { printf 'Hushbeam: %s\n' "$*" >&2; exit 1; }
  case "$prefix" in /*) ;; *) fail 'HUSHBEAM_PREFIX must be an absolute path.' ;; esac
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) platform=darwin-arm64; digest=cc1d1c0a3c54235ead5468a7222488337f5b488b63477257a5ed138bb0f64913 ;;
    Darwin-x86_64) platform=darwin-x64; digest=9ec0cd2a49250aa09ff4bd52a1ae08e8910aba7550a7708ea37ce88ce9efb770 ;;
    Linux-aarch64|Linux-arm64) platform=linux-arm64; digest=118b59303878a728bac23460e8d14458ccb0a202cb761a7b50d4aadc3e2497ef ;;
    Linux-x86_64) platform=linux-x64; digest=2c90acb5f8cd886548de4e3d8f147725ac5a77e4d7c9e369fbe0a9b49c3fdfcb ;;
    *) fail 'Unsupported platform. See the source build instructions on GitHub.' ;;
  esac
  mkdir -p "$bin" "$store"
  if [ -L "$bin/hushbeam" ]; then
    case "$(readlink "$bin/hushbeam")" in
      "$store"/*/hushbeam) ;;
      *) fail "Another program owns $bin/hushbeam. Choose a different HUSHBEAM_PREFIX." ;;
    esac
  elif [ -e "$bin/hushbeam" ]; then
    fail "An existing file occupies $bin/hushbeam. Choose a different HUSHBEAM_PREFIX."
  fi
  tmp=$(mktemp -d "$store/.install.XXXXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' HUP INT TERM
  if [ ! -x "$target/hushbeam" ]; then
    [ ! -e "$target" ] || fail "Incomplete installation at $target. Move it aside and retry."
    printf 'Downloading Hushbeam %s for %s…\n' "$version" "$platform"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$base/hushbeam-$platform.tar.gz" -o "$tmp/package.tgz"
    if command -v sha256sum >/dev/null 2>&1; then
      actual=$(sha256sum < "$tmp/package.tgz")
    elif command -v shasum >/dev/null 2>&1; then
      actual=$(shasum -a 256 < "$tmp/package.tgz")
    else
      fail 'Install sha256sum or shasum to verify this package.'
    fi
    [ "${actual%% *}" = "$digest" ] || fail 'SHA-256 mismatch. No package was installed.'
    mkdir "$tmp/release"
    tar -xzf "$tmp/package.tgz" -C "$tmp/release"
    [ "$("$tmp/release/hushbeam" version)" = "$version" ] || fail 'Unexpected release version.'
    RELEASE_DISTRIBUTION=none RELEASE_TMP="$tmp/check" "$tmp/release/runtime/bin/hushbeam" eval ':crypto.strong_rand_bytes(1)' || fail 'This runtime cannot start on this machine.'
    mv "$tmp/release" "$target"
  fi
  ln -s "$target/hushbeam" "$tmp/hushbeam"
  mv -f "$tmp/hushbeam" "$bin/hushbeam"
  printf 'Installed Hushbeam %s in %s\n' "$version" "$bin"
  case ":${PATH:-}:" in
    *:"$bin":*) printf 'Run: hushbeam start\n' ;;
    *) printf 'Run: "%s/hushbeam" start\nFor shorter commands, add %s to PATH.\n' "$bin" "$bin" ;;
  esac
)

# Keep execution last so a truncated download cannot run part of the installer.
install_hushbeam
