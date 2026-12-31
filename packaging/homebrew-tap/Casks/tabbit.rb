cask "tabbit" do
  version "0.8.0"
  sha256 "0ff5d4e5efc1327a46a8b15d7a58151ef476f66c7920e58e9bb91dcbb160e518"

  url "https://github.com/platret/tabbit/releases/download/v#{version}/Tabbit.dmg"
  name "Tabbit"
  desc "Local AI autocomplete for nearly any app"
  homepage "https://tabbit.alexplatret.com/"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Tabbit.app"

  uninstall quit: "app.tabbit.Tabbit"

  zap trash: [
    "~/Library/Application Support/Tabbit",
    "~/Library/Caches/app.tabbit.Tabbit",
    "~/Library/HTTPStorages/app.tabbit.Tabbit",
    "~/Library/Preferences/app.tabbit.Tabbit.plist",
    "~/Library/Saved Application State/app.tabbit.Tabbit.savedState",
    "~/Library/WebKit/app.tabbit.Tabbit",
  ]
end
