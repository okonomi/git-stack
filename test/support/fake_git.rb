# frozen_string_literal: true

# For the tests that need a git which counts, fails or is too old.

# Found before anything changes PATH, or the fake one would call itself. `which`, as
# without a shell there is no `command` to run on Linux.
$real_git = `which git`.strip
$fake_git_dir = "#{$tmp}/fake-git"
system("mkdir '#{$fake_git_dir}'")

# Make the fake git run `script`, in sh, and then the real one, unless `script` exits.
def fake_git(script)
  system("cat > '#{$fake_git_dir}/git' <<'EOF'\n#!/bin/sh\n#{script}\nexec '#{$real_git}' \"$@\"\nEOF\n")
  system("chmod +x '#{$fake_git_dir}/git'")
end

# The block's commands find the fake git. Commits made in it would go through it too.
def with_fake_git
  path = ENV.fetch("PATH", "")
  ENV["PATH"] = "#{$fake_git_dir}:#{path}"
  yield
  ENV["PATH"] = path
end
