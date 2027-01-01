# frozen_string_literal: true

# restack: replaying descendants onto an updated parent, and what it declines to touch.

require_relative "support/helper"

section "restack replays descendants onto the updated parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a")
commit("a2.txt", "a2")
setup("git checkout -q feat-b")
run("restack")
show("feat-b behind feat-a", "git rev-list --count feat-b..feat-a")
puts "feat-b contains a2: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' a2$' || true`.strip}"
show("HEAD", "git branch --show-current")

section "restack leaves a conflicting rebase in progress"
new_repo
gsq("create feat-a")
setup("echo from-a > shared.txt && git add shared.txt && git commit -qm a-shared")
gsq("create feat-b")
setup("echo from-b > shared.txt && git add shared.txt && git commit -qm b-shared")
setup("git checkout -q feat-a")
setup("echo changed-a > shared.txt && git add shared.txt && git commit -qm a-conflict")
setup("git checkout -q feat-b")
run("restack")
puts "rebase in progress: #{`cd #{$repo} && git status | grep -c 'rebase in progress' || true`.strip}"

section "restack leaves an untracked branch alone"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("untrack") # feat-a is current; drop its parent
run("restack") # must NOT rebase feat-a onto the trunk
show("HEAD", "git branch --show-current")

section "restack falls back to merge-base when stackBase is unrecorded"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git config --unset branch.feat-b.stackBase") # simulate a pre-stackBase branch
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
setup("git checkout -q feat-b")
run("restack")
show("feat-b behind feat-a", "git rev-list --count feat-b..feat-a")
show("feat-b commits above feat-a", "git rev-list --count feat-a..feat-b")
puts "feat-b contains a2: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' a2$' || true`.strip}"
puts "feat-b contains b1: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' b1$' || true`.strip}"
show("feat-b stackBase == feat-a tip (re-recorded)",
     'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse feat-a)" && echo yes || echo no')

# feat-b sits on the old copies of a1 and a2, feat-a having been rebased onto main
# outside git-stack. Re-applying the old a1 onto a2 is an add/add conflict on x.txt.
def stack_on_rewritten_parent
  new_repo
  gsq("create feat-a"); commit("x.txt", "a1"); commit("x.txt", "a2")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q main"); commit("m.txt", "m2")
  setup("git checkout -q feat-a && git rebase -q main")
  setup("git checkout -q feat-b")
end

def show_replayed_on_rewritten_parent
  show("feat-b behind feat-a", "git rev-list --count feat-b..feat-a")
  show("feat-b commits above feat-a", "git rev-list --count feat-a..feat-b")
  puts "feat-b contains b1: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' b1$' || true`.strip}"
end

section "restack skips a rewritten parent's old copies when stackBase is not in the branch"
stack_on_rewritten_parent
# a base recorded by a restack that a later reset of feat-b undid
setup("git config branch.feat-b.stackBase $(git rev-parse feat-a)")
run("restack")
show_replayed_on_rewritten_parent

section "restack skips a rewritten parent's old copies when stackBase is unrecorded"
stack_on_rewritten_parent
setup("git config --unset branch.feat-b.stackBase")
run("restack")
show_replayed_on_rewritten_parent

section "restack on an untracked branch replays what is stacked on it"
new_repo
setup("git checkout -q -b plain"); commit("p.txt", "p1")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q plain"); commit("p2.txt", "p2")
run("restack")
show("feat-a behind plain", "git rev-list --count feat-a..plain")

section "restack heals no orphan, neither its own nor another stack's"
new_repo
gsq("create gone"); commit("g.txt", "g1")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main && git branch -D gone")
gsq("create feat-b"); commit("b.txt", "b1")
run("restack")
setup("git checkout -q feat-a")
run("restack")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

# A hook that fails on the way back stands in for whatever keeps git from
# returning; its exit status becomes `git checkout`'s.
section "restack fails when it cannot return to the branch it started on"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
setup("printf '#!/bin/sh\\ntest \"$(git branch --show-current)\" != feat-a\\n' > .git/hooks/post-checkout && chmod +x .git/hooks/post-checkout")
run("restack")

# Both branches merged `shared`, so they have two merge-bases, and git names the newer:
# `shared`. Going by that one alone, the base would look like it was not in feat-a yet,
# and replaying from it would replay `shared` over feat-a's edit of it.
section "restack sees that the base is in the parent when there are two merge-bases"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q -b shared main && echo s1 > s.txt && git add s.txt && GIT_COMMITTER_DATE='2002-01-01T00:00:00 +0000' git commit -qm s1")
setup("git checkout -q feat-b && git merge -q --no-edit shared")
setup("git checkout -q feat-a && git merge -q --no-edit shared")
commit("s.txt", "s2")
run("restack")
show("feat-b's own commits", "git log --no-merges --format=%s feat-a..feat-b")
