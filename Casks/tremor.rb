cask "tremor" do
  version "0.1.0"
  sha256 "6e5e9d374c8d96c26efa3a101c738aea26af981dc5f3c614915de4e332801975"

  url "https://github.com/splitwireml/tremor/releases/download/v#{version}/Tremor-#{version}-macos.zip"
  name "Tremor"
  desc "Ultra-lightweight macOS menu bar network seismograph and signal drop predictor"
  homepage "https://github.com/splitwireml/tremor"

  depends_on macos: ">= :ventura"

  app "Tremor.app"

  zap trash: [
    "~/Library/Application Support/Tremor",
    "~/Library/Preferences/com.tremor.network-seismograph.plist",
  ]
end
