# frozen_string_literal: true

# Harness shared by the snapshot tests in test/*_test.rb. Under test/support/ so
# that neither `spin test`'s `test/*.rb` glob nor CI's `test/*_test.rb` picks it
# up as a test.
#
# Each test file drives git-stack through scenarios in throwaway repositories and
# prints a transcript of every command's output and exit status. `spin test`
# diffs it against the committed `test/<name>_test.rb.expected`; the snapshot is
# the only oracle. After an intentional behaviour change, regenerate it:
#
#     spin test --regen
#     ruby test/sync_test.rb > test/sync_test.rb.expected   # one file, CRuby only
#
# GIT_STACK points the tests at another build (default: bin/git-stack.rb under
# CRuby):
#
#     GIT_STACK="$PWD/build/bin/git-stack" ruby test/sync_test.rb
#
# Written in the same Spinel subset as git-stack itself: backticks and `system`,
# no File/Dir/tmpdir.

# Captured up front, because each scenario cd's into its own repo.
$root = `pwd`.strip

# Fixed dates so commits hash reproducibly: the conflict message prints a base
# SHA, and the CRuby and Spinel runs must match byte for byte. `system` passes
# this environment on to every git commit below.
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

# Holds every repository a test file makes, and what the scenarios put beside them.
# Nothing else deletes them: they pile up by the hundred with each run of the suite.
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

# Run a shell command in the current repo, discarding output: state a later
# git-stack command reveals.
def setup(cmd)
  system("cd #{$repo} && #{cmd} >/dev/null 2>&1")
end

# Run git-stack quietly (for building up a stack before the command under test).
def gsq(args)
  setup("#{$gs} #{args}")
end

# Run git-stack and record its combined output and exit status in the snapshot.
# The scenario's temp directory, which worktree and lock paths sit under, prints
# as `<repo>`.
def run(args)
  puts "$ git stack #{args}"
  out = `cd #{$repo} && #{$gs} #{args} 2>&1`
  rc = $? == 0 ? "0" : "1"
  # The resolved spelling first: on macOS it contains the other.
  print out.gsub($real, "<repo>").gsub($repo, "<repo>")
  puts "[exit #{rc}]"
end

# Print a labelled, deterministic piece of repository state.
def show(label, cmd)
  puts "#{label}: #{gval(cmd)}"
end

def gval(cmd)
  `cd #{$repo} && #{cmd} 2>/dev/null`.strip
end

# An empty directory, deleted with the rest when the file ends.
def new_dir
  `mktemp -d '#{$tmp}/tmp.XXXXXX'`.strip
end

# Create a fresh repo with a single commit on `main` and make it current.
def new_repo
  $repo = new_dir
  $real = gval("pwd -P")
  setup("git init -q -b main")
  setup("git config user.email test@example.com")
  setup("git config user.name Test")
  setup("git config commit.gpgsign false")
  setup("echo base > file.txt && git add file.txt && git commit -qm base")
end

# commit <file> <message>
def commit(file, msg)
  setup("echo #{msg} > #{file} && git add #{file} && git commit -qm #{msg}")
end
