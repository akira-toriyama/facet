# The source of this formula is packaging/homebrew/facet.rb in
# akira-toriyama/facet. Edit that file, not Formula/facet.rb in
# akira-toriyama/homebrew-tap. At every published release of facet, the
# update-tap workflow copies the file from the release tag over the tap's
# formula and fills in `url` and `sha256`, which hold placeholders in the
# source. The workflow refuses to overwrite an edit made in the tap unless the
# file at the release tag holds the same edit.
class Facet < Formula
  desc "Workspace + window manager for macOS — tree sidebar & TS3-style grid"
  homepage "https://github.com/akira-toriyama/facet"
  url "https://github.com/akira-toriyama/facet/archive/refs/tags/v0.0.0.tar.gz"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "MIT"
  head "https://github.com/akira-toriyama/facet.git", branch: "main"

  # swift-tools-version 6.0 requires a Swift 6 toolchain. Builds with
  # the Xcode CLT swift just as well as a full Xcode.app — no full
  # IDE required at install time. macOS 26 (Tahoe) is the floor:
  # facet's Package.swift declares `platforms: [.macOS("26.0")]`.
  depends_on macos: :tahoe

  def install
    # A plist that holds only the version, for the linker to put into the
    # binary. Bundle.main reads this plist when facet starts through the
    # bin/facet symlink.
    system "/usr/libexec/PlistBuddy", "-c",
           "Add :CFBundleShortVersionString string #{version}", buildpath/"version.plist"

    # SwiftPM resolves sill + swift-toml-edit (and their transitive
    # packages) from GitHub; --disable-sandbox lets swiftpm fetch and
    # write its cache under brew's restricted home.
    system "swift", "build", "--disable-sandbox", "-c", "release",
           "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
           "-Xlinker", "__info_plist", "-Xlinker", buildpath/"version.plist"

    app = prefix/"Facet.app"
    (app/"Contents/MacOS").mkpath
    (app/"Contents/Resources").mkpath
    cp "Info.plist", app/"Contents/Info.plist"
    cp ".build/release/facet", app/"Contents/MacOS/facet"

    # Info.plist's CFBundleIconFile = AppIcon.
    cp "AppIcon.icns", app/"Contents/Resources/AppIcon.icns" if File.exist?("AppIcon.icns")

    # Stamp the release version, as package.sh does from the git tag: a
    # tarball has no tag, and the committed Info.plist value is only a
    # fallback.
    system "/usr/libexec/PlistBuddy", "-c",
           "Set :CFBundleShortVersionString #{version}", app/"Contents/Info.plist"

    # Ship the signing script under share/: the user runs it once in a
    # terminal to create the persistent identity (the caveats).
    pkgshare.install "setup-signing-cert.sh", "app.vars" # the script reads app.vars beside it
    chmod 0755, pkgshare/"setup-signing-cert.sh"

    # Ad-hoc sign the bundle. The persistent "facet Local Signing"
    # identity is not used here: an install cannot reach the user's login
    # keychain (measured on perch, see Formula/perch.rb). The user runs
    # `facet daemon --resign` once after install / upgrade to swap in the stable
    # identity — same pattern as chord and wand.
    system "codesign", "--force", "--sign", "-", app

    # Same binary doubles as the thin CLI client (`facet view --open tree`,
    # `facet daemon --resign`, …).
    bin.install_symlink app/"Contents/MacOS/facet" => "facet"
  end

  def caveats
    <<~EOS
      facet is a GUI agent (LSUIElement) — workspace + window
      manager using only public macOS Accessibility APIs.

      ── One-time signing setup (preserves Accessibility + Screen
         Recording grants across upgrades) ──

      Homebrew's build sandbox can't touch your login keychain, so
      `brew install`/`brew upgrade facet` produces an ad-hoc-signed
      Facet.app — macOS would otherwise re-prompt for Accessibility
      + Screen Recording every upgrade. Run these ONCE on first
      install:

        #{opt_pkgshare}/setup-signing-cert.sh   # "facet Local Signing"
        facet daemon --resign                    # re-signs + restart

      After every subsequent `brew upgrade facet`, just run:

        facet daemon --resign

      Verify the persistent identity took:

        codesign -dvv #{opt_prefix}/Facet.app
        # expect: Authority="facet Local Signing"

      ── First-run setup ──

      Launch the panel:
        open #{opt_prefix}/Facet.app

      Grant Accessibility to "facet" on first launch (System Settings →
      Privacy & Security → Accessibility) or clicks/drags will not
      work. Grant Screen Recording too if you want grid-view
      thumbnails.

      Drop in a config:
        curl --create-dirs -o ~/.config/facet/config.toml \\
          https://raw.githubusercontent.com/akira-toriyama/facet/main/config.toml

      CLI (no GUI / Accessibility needed):
        facet view --open tree        # or grid, rail
        facet daemon --theme dracula  # until the next launch
        facet --help                  # every command
    EOS
  end

  test do
    # The version comes from Facet.app's Info.plist, which facet finds through
    # the bin/facet symlink.
    assert_match version.to_s, shell_output("#{bin}/facet --version")
    # facet --version does not read the plist that install puts into the
    # binary, so that plist has a check of its own.
    assert_match "\"CFBundleShortVersionString\" = \"#{version}\";",
                 shell_output("launchctl plist __TEXT,__info_plist #{bin}/facet")
    assert_match "USAGE", shell_output("#{bin}/facet --help")
  end
end
