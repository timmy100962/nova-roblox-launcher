#!/bin/sh
# Installs or updates Nova Launcher from its latest GitHub release. Your Nova settings are kept.
set -eu
repo="azanedits6-cyber/nova-roblox-launcher"
url="https://github.com/$repo/releases/latest/download"
name="Nova Launcher.app"
fail() { echo "Nova was not installed: $1" >&2; exit 1; }

# Everything is in main, so a download that stops halfway runs nothing.
main() {
  [ "$(uname -s)" = Darwin ] || fail "it only runs on a Mac."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "it needs a Mac with Apple silicon (M1 or newer)."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "it needs macOS 14 or newer."
  dest="/Applications"
  [ -w "$dest" ] || { dest="$HOME/Applications"; mkdir -p "$dest"; }
  app="$dest/$name"
  if [ -e "$app" ]; then
    [ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null)" = local.novalauncher.mac ] ||
      fail "a different app is already at $app."
    ! pgrep -f "^$app/Contents/MacOS/" >/dev/null || fail "quit Nova Launcher, then run this again."
  fi

  tmp=$(mktemp -d)
  stage="$dest/.nova-install-$$.app"
  trap 'rm -rf "$tmp" "$stage"' EXIT
  trap 'exit 1' INT TERM HUP
  echo "Downloading Nova Launcher..."
  for file in Nova-Launcher.zip Nova-Launcher.zip.sha256; do
    curl -fsSL --proto '=https' --retry 2 -o "$tmp/$file" "$url/$file" || fail "the download failed. Check your connection and try again."
  done
  (cd "$tmp" && shasum -a 256 -c Nova-Launcher.zip.sha256 >/dev/null 2>&1) || fail "the download was damaged. Try again."
  ditto -x -k "$tmp/Nova-Launcher.zip" "$tmp/new"
  codesign --verify --strict "$tmp/new/$name" 2>/dev/null || fail "the downloaded app is damaged. Try again."

  ditto "$tmp/new/$name" "$stage"
  if [ -e "$app" ]; then mv "$app" "$tmp/old.app"; fi
  if ! mv "$stage" "$app"; then
    if [ -e "$tmp/old.app" ]; then mv "$tmp/old.app" "$app"; fi
    fail "could not write to $dest."
  fi
  echo "Installed Nova Launcher $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") in $dest."
  echo "Open it with: open \"$app\""
}
main
