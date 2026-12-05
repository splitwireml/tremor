cask "tremor" do
  version "0.1.0"
  sha256 :no_check # Replace with `shasum -a 256 dist/Tremor-0.1.0-macos.zip` when publishing a GitHub release

  url "https://github.com/splitwireml/tremor/releases/download/v#{version}/Tremor-#{version}-macos.zip"
  name "Tremor"
  desc "Ultra-lightweight macOS menu bar network seismograph and signal drop predictor"
  homepage "https://github.com/splitwireml/tremor"

  depends_on macos: ">= :ventura"

  app "Tremor.app"

  zap trash: [
    "~/Library/Preferences/com.tremor.network-seismograph.plist",
  ]
end
