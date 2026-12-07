# Releasing Cove

Releases are made from the maintainer's Mac with `scripts/release-local.sh`:

1. Add the new version's section to `CHANGELOG.md`, with today's date.
2. Bump `VERSION` and commit both files to `main`.
3. Run the script:

   ```bash
   SIGN_IDENTITY="Developer ID Application: <Name> (<TEAMID>)" NOTARY_PROFILE=cove scripts/release-local.sh
   ```

The script does four things:

- builds the universal DMG, then signs and notarizes it;
- creates the GitHub release `v<version>`, with that version's changelog section as the notes;
- adds the update to the Sparkle appcast on `gh-pages`, signed with the EdDSA key in the login keychain (account `cove`);
- updates `Casks/cove.rb` in `rakshit087/homebrew-tap`.

## One-time setup on the Mac

- **Developer ID Application certificate.** In Xcode, open Settings → Accounts, select the team and click Manage Certificates. Then choose + and Developer ID Application. Check it with `security find-identity -v -p codesigning`.
- **If notarization times out** (a new team's first submissions can take an hour or more), wait with `xcrun notarytool wait <id> --keychain-profile cove`, then run the script again with `REUSE_APP=1`. That staples the app that was already notarized instead of rebuilding it.
- **Notary profile.** Run `xcrun notarytool store-credentials cove` and give it your Apple ID, your Team ID and an app-specific password from account.apple.com. The password stays in your keychain.

Without `SIGN_IDENTITY`, the script makes an ad hoc signed build that is not notarized. The release notes and the cask then explain the **Open Anyway** step.

## Releasing from CI instead

`.github/workflows/release.yml` can do the same on a tag push. It is off until the repository variable `RELEASE_SIGNING` is `on`. It needs these secrets in the `release` environment:

- `DEVELOPER_ID_P12_BASE64`
- `DEVELOPER_ID_P12_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `ASC_KEY_P8`
- `ASC_KEY_ID`
- `ASC_ISSUER_ID`
- `SPARKLE_ED_PRIVATE_KEY`
- `HOMEBREW_TAP_TOKEN`
