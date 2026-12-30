#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
# The four groups are independent, so they run at the same time.
models() {
  swiftc -swift-version 5 Sources/Models.swift Sources/SocialURL.swift Sources/HelperStep.swift Tests/main.swift -o .build/model-tests && .build/model-tests
}
integration() {
  swiftc -swift-version 5 Sources/Models.swift Sources/RobloxModBuilder.swift Sources/RobloxLoadingArt.swift Sources/RobloxPacks.swift Sources/RobloxFlags.swift Sources/BuiltInAssets.swift Sources/GameShaders.swift Sources/RobloxSky.swift Sources/SkyFinder.swift Sources/LiveSky.swift Sources/GameSky.swift Sources/Crosshair.swift Sources/ModDownload.swift Tests/Integration/main.swift -framework AppKit -framework ImageIO -framework UniformTypeIdentifiers -o .build/integration-tests &&
    .build/integration-tests "$PWD/Resources/Presets"
}
hud() {
  swiftc -swift-version 5 -target arm64-apple-macosx14.0 -Xlinker -weak_framework -Xlinker FoundationModels ${(f)"$(ls Sources/*.swift | grep -v NovaApp.swift)"} Tests/HUD/main.swift -o .build/hud-tests || return 1
  local home=$(mktemp -d) # Its own empty settings, so your real ones aren't touched.
  CFFIXED_USER_HOME="$home" .build/hud-tests
}
social() {
  if command -v node >/dev/null && node -e "require('node:sqlite')" >/dev/null 2>&1; then
    node --test Tests/social.test.mjs Tests/supabase.test.mjs
  else
    echo "Social tests skipped. Install Node.js 22.13 or later to run them."
  fi
}
models & a=$!
integration & b=$!
social & c=$!
hud & d=$!
failed=0
for job in $a $b $c $d; do wait $job || failed=1; done
exit $failed
