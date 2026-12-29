# Homebrew formula for Spinel, pinned for git-stack's build rather than as a
# general-purpose package. `brew install --HEAD okonomi/git-stack/spinel` builds
# upstream `master` for trying the latest.
#
# REVISION must match SPINEL_REF in .github/workflows/ci.yml and the
# SessionStart hook; CI fails when the three disagree.
class Spinel < Formula
  # The commit the release below was cut from. `install` checks it against the
  # archive, so bumping only one of the two fails.
  REVISION = "955e161b4b8b7ddd0b366c81505caae6a6588631".freeze

  desc "Ahead-of-time Ruby compiler (pinned build for git-stack)"
  homepage "https://github.com/matz/spinel"
  # The release's own archive, not GitHub's generated one: only this carries the
  # vendored prism and rbs sources and the revision `spinel --version` prints.
  url "https://github.com/matz/spinel/releases/download/2026.12.22.1/spinel-2026.12.22.1.tar.xz"
  sha256 "25275d5aa3a71d3e6bee31b15479a54b2de46ad42e839c0ff033ce3a70b4d8ac"
  license "MIT"

  head do
    url "https://github.com/matz/spinel.git", branch: "master"

    # `make deps` curls these gems for their C sources, but Homebrew builds
    # without network. Keep them at master's PRISM_VERSION / RBS_VERSION.
    resource "prism" do
      url "https://rubygems.org/gems/prism-1.9.0.gem"
      sha256 "7b530c6a9f92c24300014919c9dcbc055bf4cdf51ec30aed099b06cd6674ef85"
    end

    resource "rbs" do
      url "https://rubygems.org/gems/rbs-4.3.0.gem"
      sha256 "b8d2b93b10b13599251ffc47545773b10856ca42be83b1339c743e28ed4c9ee0"
    end
  end

  # `make` generates a header with a script that requires the prism gem, and the
  # ruby on the build PATH is otherwise macOS's 2.6, which lacks it.
  depends_on "ruby" => :build

  def install
    if build.head?
      # Laid out as `make deps` would leave them, so its targets are already
      # satisfied. A .gem is a tar wrapping data.tar.gz.
      { "prism" => buildpath/"vendor/prism",
        "rbs"   => buildpath/"vendor/rbs" }.each do |name, dest|
        resource(name).stage do
          gem = Dir["*.gem"].first
          system "tar", "-xf", gem, "data.tar.gz"
          dest.mkpath
          system "tar", "-xzf", "data.tar.gz", "-C", dest
        end
      end
    else
      rev = (buildpath/".spinel-dist").read.lines.first.to_s.strip
      odie "archive was cut from #{rev}, not REVISION" if rev.empty? || !REVISION.start_with?(rev)
    end

    system "make", "deps" # no-op: vendor/ is already populated
    system "make"
    # The binaries find their runtime lib through their own realpath, so they
    # keep working behind Homebrew's bin symlinks and from another formula's
    # build.
    system "make", "install", "PREFIX=#{prefix}"
  end

  test do
    assert_path_exists bin/"spin"
    system bin/"spin", "--help"
  end
end
