cask "tremor" do
  version "0.1.0"
  sha256 "6e5e9d374c8d96c26efa3a101c738aea26af981dc5f3c614915de4e332801975"

  url "https://github.com/splitwireml/tremor/releases/download/v#{version}/Tremor-#{version}-macos.zip"
  name "Tremor"
  desc "Ultra-lightweight macOS menu bar network seismograph and signal drop predictor"
  homepage "https://github.com/splitwireml/tremor"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "Tremor.app"

  # Clear quarantine on ad-hoc signed releases so Gatekeeper does not block launch ("Tremor" Not Opened).
  if respond_to?(:preflight_steps)
    preflight_steps do
      run "/usr/bin/xattr",
          args:         ["-dr", "com.apple.quarantine", "{{staged_path}}/Tremor.app"],
          must_succeed: false,
          print_stderr: false
    end

    postflight_steps do
      run "/usr/bin/xattr",
          args:         ["-dr", "com.apple.quarantine", "{{appdir}}/Tremor.app"],
          must_succeed: false,
          print_stderr: false
    end
  else
    preflight do
      system_command "/usr/bin/xattr",
                     args:         ["-dr", "com.apple.quarantine", "#{staged_path}/Tremor.app"],
                     must_succeed: false,
                     print_stderr: false
    end

    postflight do
      system_command "/usr/bin/xattr",
                     args:         ["-dr", "com.apple.quarantine", "#{appdir}/Tremor.app"],
                     must_succeed: false,
                     print_stderr: false
    end
  end

  zap trash: [
    "~/Library/Application Support/Tremor",
    "~/Library/Preferences/com.tremor.network-seismograph.plist",
  ]
end
