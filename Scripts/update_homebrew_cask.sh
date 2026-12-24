#!/usr/bin/env zsh
# Updates wushaonan/homebrew-tap Casks/auranotch.rb to match a published GitHub Release tag.
# Usage: ./Scripts/update_homebrew_cask.sh v1.2.2
set -euo pipefail

TAG="${1:?Usage: $0 vX.Y.Z}"
VERSION="${TAG#v}"

echo "🔎 Fetching SHA256 for AuraNotch ${TAG} from GitHub Releases..."
DMG_SHA=$(gh release view "$TAG" --repo wushaonan/AuraNotch --json assets \
  --jq ".assets[] | select(.name == \"AuraNotch-${TAG}.dmg\") | .digest" | sed 's/^sha256://')

if [ -z "$DMG_SHA" ]; then
    echo "❌ Could not resolve SHA256 for AuraNotch-${TAG}.dmg" >&2
    exit 1
fi

CASK_CONTENT=$(cat << EOF
cask "auranotch" do
  version "${VERSION}"
  sha256 "${DMG_SHA}"

  url "https://github.com/wushaonan/AuraNotch/releases/download/v#{version}/AuraNotch-v#{version}.dmg"
  name "AuraNotch"
  desc "Zero-dependency native Swift 6 macOS Notch Dynamic Island & Flow Workstation"
  homepage "https://github.com/wushaonan/AuraNotch"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

  app "AuraNotch.app"

  zap trash: [
    "~/Library/Application Support/AuraNotch",
    "~/Library/Caches/com.auranotch.notchisland",
    "~/Library/HTTPStorages/com.auranotch.notchisland",
    "~/Library/Preferences/com.auranotch.notchisland.plist",
  ]

  caveats <<~EOS
    AuraNotch is open-source and currently unsigned with an Apple Developer notarization ticket.
    If macOS Gatekeeper blocks the first launch, either install with:
      brew install --cask --no-quarantine wushaonan/tap/auranotch
    or run:
      xattr -cr /Applications/AuraNotch.app
  EOS
end
EOF
)

EXISTING_SHA=$(gh api repos/wushaonan/homebrew-tap/contents/Casks/auranotch.rb --jq '.sha' 2>/dev/null || true)
CASK_B64=$(printf '%s\n' "$CASK_CONTENT" | base64 | tr -d '\n')

if [ -n "$EXISTING_SHA" ]; then
    gh api -X PUT repos/wushaonan/homebrew-tap/contents/Casks/auranotch.rb \
      -f "message=chore: bump auranotch cask to ${TAG}" \
      -f "content=${CASK_B64}" \
      -f "sha=${EXISTING_SHA}" >/dev/null
else
    gh api -X PUT repos/wushaonan/homebrew-tap/contents/Casks/auranotch.rb \
      -f "message=feat: add auranotch cask ${TAG}" \
      -f "content=${CASK_B64}" >/dev/null
fi

echo "✅ Updated wushaonan/homebrew-tap Casks/auranotch.rb to ${TAG} (sha256: ${DMG_SHA})"
