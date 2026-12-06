# Releasing Cove

## Unsigned releases (now)

Until Cove has an Apple Developer ID, releases are made by hand from the maintainer's Mac:

1. Bump `VERSION` and commit it to `main`.
2. Run `scripts/release-unsigned.sh`.

The script builds the universal DMG and creates the GitHub release `v<version>`. It adds the update to the Sparkle appcast on `gh-pages` and updates `Casks/cove.rb` in `rakshit087/homebrew-tap`. The appcast is signed with the EdDSA key in the login keychain (account `cove`).

These builds are ad hoc signed and not notarized. Users have to click **Open Anyway** once, or remove the quarantine flag. After that, Sparkle updates them in place.

## Signed releases (once the Developer ID is set up)

1. Add these secrets to the `release` environment:
   - `DEVELOPER_ID_P12_BASE64`
   - `DEVELOPER_ID_P12_PASSWORD`
   - `KEYCHAIN_PASSWORD`
   - `ASC_KEY_P8`
   - `ASC_KEY_ID`
   - `ASC_ISSUER_ID`
   - `SPARKLE_ED_PRIVATE_KEY`
   - `HOMEBREW_TAP_TOKEN`
2. Set the repository variable `RELEASE_SIGNING` to `on`.
3. Push a tag `v<version>` that matches `VERSION`.

`.github/workflows/release.yml` then signs, notarizes and publishes the release, the appcast and the cask. Remove the "not signed" notes from the README and the site at the same time.
