#!/usr/bin/env bash
# Publish a release of Cove from this Mac.
#
# Signed: set SIGN_IDENTITY ("Developer ID Application: ...") and NOTARY_PROFILE (a profile
# saved with `xcrun notarytool store-credentials`). Without them the build is ad hoc signed and
# not notarized, and the release notes and cask say so.
#
# It builds dist/Cove-<version>.dmg, creates the GitHub release v<version>, adds the update
# to the Sparkle appcast on gh-pages (signed with the EdDSA key in the login keychain,
# account "cove"), and writes Casks/cove.rb in rakshit087/homebrew-tap.
#
# The release notes are the VERSION's section of CHANGELOG.md.
#
# Usage: [SIGN_IDENTITY=... NOTARY_PROFILE=...] scripts/release-local.sh   (needs gh with push access)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"
REPO=rakshit087/cove
TAP=rakshit087/homebrew-tap
DMG="dist/Cove-$VERSION.dmg"
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin
WORK="$(mktemp -d)"
trap 'git worktree remove --force "$WORK/pages" 2>/dev/null || true; rm -rf "$WORK"' EXIT

if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists. Bump VERSION first." >&2; exit 1
fi

SIGNED=0
if [ -n "${SIGN_IDENTITY:-}" ]; then SIGNED=1; : "${NOTARY_PROFILE:?set NOTARY_PROFILE too}"; fi

echo "==> Building $DMG (signed: $SIGNED)"
if [ "$SIGNED" = 1 ]; then SIGN_IDENTITY="$SIGN_IDENTITY" NOTARY_PROFILE="$NOTARY_PROFILE" scripts/release.sh
else DRY_RUN=1 scripts/release.sh; fi
SHA="$(cut -d' ' -f1 "$DMG.sha256")"

echo "==> Publishing the GitHub release"
# This version's section of CHANGELOG.md, without its heading.
awk -v v="$VERSION" '$0 ~ "^## \\[" v "\\]" {on=1; next} on && /^## \[/ {exit} on' CHANGELOG.md > "$WORK/changes.md"
if [ ! -s "$WORK/changes.md" ]; then echo "CHANGELOG.md has no section for $VERSION" >&2; exit 1; fi
{
  if [ "$SIGNED" = 0 ]; then
cat <<NOTES
This build is **not signed by Apple** yet. The first time you open Cove, macOS says it can't check it for malware. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run this once:

\`\`\`bash
xattr -dr com.apple.quarantine /Applications/Cove.app
\`\`\`

Cove updates itself from here on, including to signed builds when they come.
NOTES
    echo
  fi
  cat "$WORK/changes.md"
  echo
  echo "Install with Homebrew: \`brew install --cask rakshit087/tap/cove\`, or download the DMG below and drag Cove to Applications."
} > "$WORK/notes.md"
gh release create "$TAG" "$DMG" "$DMG.sha256" -R "$REPO" --target "$(git rev-parse HEAD)" \
  --title "Cove $VERSION" --notes-file "$WORK/notes.md"

echo "==> Updating the appcast on gh-pages"
git fetch -q origin gh-pages
git worktree add -q --detach "$WORK/pages" origin/gh-pages
mkdir -p "$WORK/feed"
[ -f "$WORK/pages/appcast.xml" ] && cp "$WORK/pages/appcast.xml" "$WORK/feed/"
cp "$DMG" "$WORK/feed/"
"$SPARKLE_BIN/generate_appcast" --account cove \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --link "https://github.com/$REPO" \
  --full-release-notes-url "https://github.com/$REPO/releases" \
  --maximum-deltas 0 "$WORK/feed"
cp "$WORK/feed/appcast.xml" "$WORK/pages/appcast.xml"
(cd "$WORK/pages" && git add appcast.xml && git commit -qm "appcast: Cove $VERSION" && git push -q origin HEAD:gh-pages)

echo "==> Updating the Homebrew tap"
gh repo view "$TAP" >/dev/null 2>&1 || gh repo create "$TAP" --public \
  --description "Homebrew tap for Cove, a Mac app for Colima" --add-readme
gh repo clone "$TAP" "$WORK/tap" -- -q
mkdir -p "$WORK/tap/Casks"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA/" packaging/homebrew/cove.rb \
  | awk -v unsigned=$((1 - SIGNED)) '{print} unsigned && /^  app "Cove.app"$/ {print ""; print "  caveats <<~EOS"; print "    Cove is not signed by Apple yet. Before the first launch, run:"; print "      xattr -dr com.apple.quarantine #{appdir}/Cove.app"; print "    or open it once and click Open Anyway in System Settings > Privacy & Security."; print "  EOS"}' \
  | sed '/^# /d' > "$WORK/tap/Casks/cove.rb"
(cd "$WORK/tap" && git add Casks/cove.rb && git commit -qm "cove $VERSION" && git push -q)

echo "Done: https://github.com/$REPO/releases/tag/$TAG"
