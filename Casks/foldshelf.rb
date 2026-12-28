# Template Homebrew cask for FoldShelf.
cask "foldshelf" do
  version "1.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/JQBuilds/FoldShelf/releases/download/v#{version}/FoldShelf-#{version}.dmg"
  name "FoldShelf"
  desc "Native macOS menu-bar file staging shelf with chronological screenshot ordering and mid-drag action wheels"
  homepage "https://github.com/JQBuilds/FoldShelf"

  livecheck do
    url "https://raw.githubusercontent.com/JQBuilds/FoldShelf/appcast/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: :sonoma

  app "FoldShelf.app"

  uninstall quit: "dev.jqbuilds.FoldShelf"

  zap trash: [
    "~/Library/Application Support/FoldShelf",
    "~/Library/Caches/dev.jqbuilds.FoldShelf",
    "~/Library/HTTPStorages/dev.jqbuilds.FoldShelf",
    "~/Library/HTTPStorages/dev.jqbuilds.FoldShelf.binarycookies",
    "~/Library/Preferences/dev.jqbuilds.FoldShelf.plist",
    "~/Library/WebKit/dev.jqbuilds.FoldShelf",
  ]
end
