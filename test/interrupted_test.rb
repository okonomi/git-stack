# frozen_string_literal: true

# A command that stops partway through recording a stack, then runs again: no commit may
# be lost by a later sync, and no branch left on a parent that is out of the stack.
#
# The nth write to git config fails, for each n in turn, so that no order of writes is
# taken to be the safe one.

require_relative "support/helper"
require_relative "support/fake_git"
require_relative "support/fake_gh"

fake_git(<<~SH)
  case "$*" in
    "config --show-scope"*|"config --get"*|"config --type"*) ;;
    "config "*)
      echo x >> "$WRITES"
      [ $(wc -l < "$WRITES") = "$FAIL_AT" ] && { echo "error: stopped here" >&2; exit 4; } ;;
  esac
SH

def stop_at(nth, args)
  with_fake_git { setup("WRITES='#{$repo}-writes' FAIL_AT=#{nth} #{$gs} #{args}") }
end

def stop_then_rerun(nth, args)
  stop_at(nth, args)
  stopped = $? == 0 ? "ran through" : "stopped"
  gsq(args)
  "#{stopped} at write #{nth}"
end

def commits(branch) = gval("git log --reverse --format=%s main..#{branch} | tr '\\n' ' '")

# main -> feat-a -> feat-b -> feat-c, one commit each.
def three_branches
  new_repo
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  gsq("create feat-c"); commit("c.txt", "c1")
end

def sync_onto_moved_main(branch)
  setup("git checkout -q main"); commit("m.txt", "m1")
  setup("git checkout -q #{branch}")
  gsq("sync")
end

section "drop: the commits of the dropped branch stay with its children"
(1..4).each do |nth|
  three_branches
  at = stop_then_rerun(nth, "drop feat-b --delete")
  sync_onto_moved_main("feat-c")
  puts "#{at}: #{commits("feat-c")}"
end

# Not run again: sync finds what the first run left.
section "parent: a branch moved down keeps the commits it was on"
(1..3).each do |nth|
  three_branches
  setup("git checkout -q feat-b")
  stop_at(nth, "parent main")
  sync_onto_moved_main("feat-b")
  puts "write #{nth}: #{commits("feat-b")}"
end

# feat-c holds feat-b's commit, but is recorded on feat-a, so its base moves up.
section "parent: so does a branch moved up"
(1..3).each do |nth|
  three_branches
  setup("git config branch.feat-c.stackParent feat-a")
  setup("git config branch.feat-c.stackBase $(git rev-parse feat-a)")
  stop_at(nth, "parent feat-b")
  sync_onto_moved_main("feat-c")
  puts "write #{nth}: #{commits("feat-c")}"
end

section "sync: the children of a branch GitHub merged leave it, and can be submitted"
(1..4).each do |nth|
  new_repo
  ENV["FAKE_GH"] = new_dir
  add_pushed_origin
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  gsq("mode github")
  gsq("submit")
  fake("merge 1")
  at = stop_then_rerun(nth, "sync")
  gsq("submit")
  submitted = $? == 0 ? "ok" : "failed"
  parent = gval("git config --get branch.feat-b.stackParent")
  # Left in a stack by itself, where its own sync finds it.
  setup("git checkout -q feat-a")
  gsq("sync")
  left = gval("git config --get-regexp '^branch\\.feat-a\\.stack(parent|base|sync)'")
  puts "#{at}: parent #{parent}, submit #{submitted}, feat-a #{left.empty? ? "out of the stack" : left}"
end

# A stack left on the old name would belong to no anchor.
section "a renamed anchor: every branch ends up on the new name"
(1..4).each do |nth|
  new_repo
  setup("git branch wt-x && git checkout -q main")
  gsq("anchor wt-x")
  setup("git checkout -q wt-x")
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git branch -m wt-x wt-z")
  stopped = stop_then_rerun(nth, "tree")
  puts "#{stopped}: #{gval("git config --get-regexp 'stack\\.?anchor$' | tr '\\n' ' '")}"
end
