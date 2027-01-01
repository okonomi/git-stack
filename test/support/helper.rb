# frozen_string_literal: true

# Harness shared by the tests in test/*_test.rb. Under test/support/ so that no glob
# picks it up as a test.
#
# Each test file runs git-stack in throwaway repositories and prints a transcript.
# `spin test` diffs it against `test/<name>_test.rb.expected`; the snapshot is the
# only oracle. After an intentional behaviour change, regenerate it:
#
#     spin test --regen
#     ruby test/sync_test.rb > test/sync_test.rb.expected   # one file, CRuby only
#
# GIT_STACK points the tests at another build:
#
#     GIT_STACK="$PWD/build/bin/git-stack" ruby test/sync_test.rb
#
# Written in the same Spinel subset as git-stack itself: no File/Dir/tmpdir.

# Captured up front, because each scenario cd's into its own repo.
$root = `pwd`.strip

# Fixed, as the conflict message prints a base SHA and CRuby and Spinel must match
# byte for byte.
ENV["GIT_AUTHOR_DATE"] = "2001-02-03T04:05:06 +0000"
ENV["GIT_COMMITTER_DATE"] = "2001-02-03T04:05:06 +0000"
# git's messages reach the transcript untranslated. Not LC_ALL=C, under which Ruby
# cannot read a non-ASCII branch name.
ENV["LANGUAGE"] = "en"

$gs = ENV.fetch("GIT_STACK", nil)
# git-stack uses no gems, and loading RubyGems is half of its start-up time.
$gs = "ruby --disable-gems #{$root}/bin/git-stack.rb" if $gs.nil? || $gs == ""
# The transcript must not depend on the terminal.
$gs = "NO_COLOR=1 #{$gs}"

# Holds every repository a test file makes. Nothing else deletes them.
$tmp = `mktemp -d`.strip
at_exit { system("rm -rf '#{$tmp}'") }

$repo = ""
# `$repo` as git reports it, symlinks resolved (macOS's /var is /private/var).
$real = ""

# --- helpers ----------------------------------------------------------------

def section(title)
  puts ""
  puts "### #{title}"
end

# Output discarded: this is state a later git-stack command reveals.
def setup(cmd)
  system("cd #{$repo} && #{cmd} >/dev/null 2>&1")
end

def gsq(args)
  setup("#{$gs} #{args}")
end

# Recorded in the snapshot. The scenario's temp directory, which worktree and lock
# paths sit under, prints as `<repo>`.
def run(args)
  puts "$ git stack #{args}"
  out = `cd #{$repo} && #{$gs} #{args} 2>&1`
  rc = $? == 0 ? "0" : "1"
  # The resolved spelling first: on macOS it contains the other.
  print out.gsub($real, "<repo>").gsub($repo, "<repo>")
  puts "[exit #{rc}]"
end

def show(label, cmd)
  puts "#{label}: #{gval(cmd)}"
end

def gval(cmd)
  `cd #{$repo} && #{cmd} 2>/dev/null`.strip
end

def new_dir
  `mktemp -d '#{$tmp}/tmp.XXXXXX'`.strip
end

def new_repo
  $repo = new_dir
  $real = gval("pwd -P")
  setup("git init -q -b main")
  setup("git config user.email test@example.com")
  setup("git config user.name Test")
  setup("git config commit.gpgsign false")
  setup("echo base > file.txt && git add file.txt && git commit -qm base")
end

def commit(file, msg)
  setup("echo #{msg} > #{file} && git add #{file} && git commit -qm #{msg}")
end

# What a scenario puts beside its repo, printed as `<repo>-...`: a bare remote, a
# second clone playing a teammate, and another worktree.
def origin = "#{$repo}-origin.git"
def other = "#{$repo}-other"
def wt = "#{$repo}-wt"

def add_origin
  setup("git init -q --bare -b main #{origin}")
  setup("git remote add origin #{origin}")
end

def add_pushed_origin
  add_origin
  setup("git push -q -u origin main")
end
