#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
# The three groups are independent, so they run at the same time.
models() {
  swiftc -swift-version 5 Sources/Models.swift Sources/SocialURL.swift Tests/main.swift -o .build/model-tests && .build/model-tests
}
integration() {
  swiftc -swift-version 5 Sources/Models.swift Sources/RobloxModBuilder.swift Sources/RobloxLoadingArt.swift Sources/RobloxPacks.swift Sources/RobloxFlags.swift Sources/BuiltInAssets.swift Sources/GameShaders.swift Tests/Integration/main.swift -framework AppKit -framework ImageIO -framework UniformTypeIdentifiers -o .build/integration-tests &&
    .build/integration-tests "$PWD/Resources/Presets"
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
failed=0
for job in $a $b $c; do wait $job || failed=1; done
exit $failed
