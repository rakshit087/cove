# Template for Casks/cove.rb in rakshit087/homebrew-tap. The release workflow fills in
# @VERSION@ and @SHA256@ and pushes it to the tap.
cask "cove" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/rakshit087/cove/releases/download/v#{version}/Cove-#{version}.dmg"
  name "Cove"
  desc "Native desktop app for Colima"
  homepage "https://github.com/rakshit087/cove"

  livecheck do
    url "https://rakshit087.github.io/cove/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: ">= :sonoma"
  depends_on formula: "colima"

  app "Cove.app"

  zap trash: [
    "~/Library/Application Support/io.github.rakshit087.cove",
    "~/Library/Caches/io.github.rakshit087.cove",
    "~/Library/HTTPStorages/io.github.rakshit087.cove",
    "~/Library/Preferences/io.github.rakshit087.cove.plist",
    "~/Library/Saved Application State/io.github.rakshit087.cove.savedState",
  ]
end
