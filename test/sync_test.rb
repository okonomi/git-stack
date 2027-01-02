# frozen_string_literal: true

# sync: healing orphans, fast-forwarding merged branches, and clamping a stale base.

require_relative "support/helper"

# One section on purpose: `tree`, `restack` and `sync` naming different roots only
# shows side by side (#80).
section "restack and sync name the same root tree draws, with an untracked parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q feat-a")
gsq("untrack")
setup("git checkout -q feat-b")
run("tree")
run("restack")
run("sync")
# an untracked parent that still EXISTS is not an orphan
show("feat-b stackParent after both", "git config --get branch.feat-b.stackParent")
show("feat-c stackParent after both", "git config --get branch.feat-c.stackParent")

section "sync reparents an orphaned branch onto trunk and restacks it"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("git checkout -q feat-b")
run("sync")
show("branch.feat-b.stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind main", "git rev-list --count feat-b..main")
show("HEAD", "git branch --show-current")

section "sync heals a multi-level orphan chain in one pass"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
# feat-c's parent chain now has two missing links
setup("git checkout -q main")
setup("git merge -q --no-edit feat-b") # feat-b already contains feat-a's commit
setup("git branch -d feat-a")
setup("git branch -d feat-b")
setup("git checkout -q feat-c")
run("sync")
show("branch.feat-c.stackParent", "git config --get branch.feat-c.stackParent")
show("feat-c behind main", "git rev-list --count feat-c..main")

section "sync reports a conflict the same way restack does"
new_repo
gsq("create feat-a")
setup("echo from-a > shared.txt && git add shared.txt && git commit -qm a-shared")
gsq("create feat-b")
setup("echo from-b > shared.txt && git add shared.txt && git commit -qm b-shared")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("echo changed-a > shared.txt && git add shared.txt && git commit -qm main-conflict")
setup("git checkout -q feat-b")
run("sync")

section "tree shows a branch whose parent was deleted, then sync fixes it"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
setup("git checkout -q feat-b")
run("tree")
gsq("sync")
run("tree")

# `tree` recommends `sync` beside any orphan, from anywhere, so `sync` has to heal it
# from anywhere (#55). other-b's parent is merely untracked: not touched.
section "sync heals an orphan in another stack when run from the trunk"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
gsq("create other-a"); commit("o.txt", "o1")
gsq("create other-b"); commit("p.txt", "p1")
setup("git checkout -q other-a")
gsq("untrack")
# from the trunk, not from the orphaned subtree
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git branch -d feat-a")
run("tree")
run("sync")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("feat-b behind main", "git rev-list --count feat-b..main")
show("other-b stackParent (untouched)", "git config --get branch.other-b.stackParent")
show("HEAD", "git branch --show-current")
run("tree")

# feat-b roots the first walk, so the sweep that heals other-b must not replay it.
section "sync heals every orphaned stack in one pass, without repeating its own"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git checkout -q main")
gsq("create other-a"); commit("o.txt", "o1")
gsq("create other-b"); commit("p.txt", "p1")
setup("git checkout -q main")
setup("git merge -q --no-edit feat-a")
setup("git merge -q --no-edit other-a")
setup("git branch -d feat-a")
setup("git branch -d other-a")
setup("git checkout -q feat-b")
run("sync")
show("feat-b stackParent", "git config --get branch.feat-b.stackParent")
show("other-b stackParent", "git config --get branch.other-b.stackParent")
show("HEAD", "git branch --show-current")

# Two commits, as a one-commit squash matches its patch-id and even a plain rebase
# would drop it, hiding the bug `--onto` exists for.
section "sync recovers a branch whose parent was squash-merged and deleted"
new_repo
gsq("create feature-a"); commit("a.txt", "a1")
commit("a.txt", "a2") # second commit on feature-a, so the squash differs from any one commit
gsq("create feature-b"); commit("b.txt", "b1")
setup("git checkout -q main")
setup("git merge --squash feature-a >/dev/null 2>&1 && git commit -qm squash-feature-a")
setup("git branch -D feature-a")
setup("git checkout -q feature-b")
run("sync")
show("feature-b stackParent", "git config --get branch.feature-b.stackParent")
show("feature-b behind main", "git rev-list --count feature-b..main")
show("feature-b commits above main", "git rev-list --count main..feature-b")
puts "feature-b contains a1: #{`cd #{$repo} && git log --oneline feature-b | grep -c ' a1$' || true`.strip}"
puts "feature-b contains a2: #{`cd #{$repo} && git log --oneline feature-b | grep -c ' a2$' || true`.strip}"
puts "feature-b contains b1: #{`cd #{$repo} && git log --oneline feature-b | grep -c ' b1$' || true`.strip}"
show("feature-b stackBase == main tip",
     'test "$(git config --get branch.feature-b.stackBase)" = "$(git rev-parse main)" && echo yes || echo no')

# feat-a has commits in `base..branch` but none above its parent, so
# `rebase --onto` would re-apply what the parent already has and conflict.
section "sync fast-forwards a branch fully merged into its parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
# feat-a becomes a strict ancestor of main, with no commits of its own
setup("git checkout -q main")
setup("git merge -q --ff-only feat-a")
commit("m.txt", "m1")
setup("git checkout -q feat-a")
run("sync")
show("feat-a behind main", "git rev-list --count feat-a..main")
show("feat-a commits above main", "git rev-list --count main..feat-a")
show("feat-a stackBase == main tip",
     'test "$(git config --get branch.feat-a.stackBase)" = "$(git rev-parse main)" && echo yes || echo no')
show("HEAD", "git branch --show-current")

# A manual `git rebase` leaves the base stale. Replaying from it would re-apply s2,
# already in feat-a, and conflict with s3.
section "sync clamps a stale stackBase to the merge-base instead of re-applying parent commits"
new_repo
gsq("create feat-a"); commit("shared.txt", "s1")
gsq("create feat-b"); commit("b.txt", "b1")
# feat-b now contains s2, but its recorded base is the old feat-a tip
setup("git checkout -q feat-a"); commit("shared.txt", "s2"); commit("a.txt", "a1")
setup("git checkout -q feat-b && git rebase -q feat-a")
# conflicts with s2, which the stale range still holds
setup("git checkout -q feat-a"); commit("shared.txt", "s3")
setup("git checkout -q feat-b")
run("sync")
show("feat-b behind feat-a", "git rev-list --count feat-b..feat-a")
show("feat-b commits above feat-a", "git rev-list --count feat-a..feat-b")
puts "feat-b contains b1: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' b1$' || true`.strip}"
puts "feat-b contains s3: #{`cd #{$repo} && git log --oneline feat-b | grep -c ' s3$' || true`.strip}"
show("feat-b stackBase == feat-a tip (re-anchored)",
     'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse feat-a)" && echo yes || echo no')

# main -> feat-a (two commits over the same line) -> feat-b, then feat-a is gone. The
# block says what main has of it.
def parent_gone
  new_repo
  gsq("create feat-a"); commit("a.txt", "a1"); commit("a.txt", "a2")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q main"); commit("m.txt", "m1")
  yield
  setup("git checkout -q feat-b && git branch -D feat-a")
  run("sync")
  show("feat-b", "git log --reverse --format=%s main..feat-b | tr '\\n' ' '")
  show("a.txt", "cat a.txt")
end

section "sync keeps the commits of a parent deleted without being merged"
parent_gone { nil }

section "sync leaves them out when main has them as a squash merge"
parent_gone do
  setup("git merge -q --squash feat-a")
  setup("git commit -qm squashed")
end

section "sync leaves out those of them main has, and keeps the rest"
parent_gone { setup("git cherry-pick feat-a~1") }

# Nothing is replayed here, so the base has to be right for the next time.
section "sync keeps them also when main has not moved yet"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -D feat-a")
run("sync")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git checkout -q feat-b")
gsq("sync")
show("feat-b", "git log --reverse --format=%s main..feat-b | tr '\\n' ' '")

# feat-a landed and feat-b did not: of what feat-c was on, only feat-b's is missing.
section "sync keeps the commits of the one of two deleted parents that was not merged"
new_repo
gsq("create feat-a"); commit("a.txt", "a1"); commit("a.txt", "a2")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main && git merge -q --squash feat-a")
setup("git commit -qm squashed")
setup("git checkout -q feat-c && git branch -D feat-a feat-b")
run("sync")
show("feat-c", "git log --reverse --format=%s main..feat-c | tr '\\n' ' '")

# feat-b's own commit is in main, so it would leave the stack, and feat-a's with it.
section "sync keeps them when the branch above the deleted one was merged"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git cherry-pick feat-b")
setup("git checkout -q feat-c && git branch -D feat-a")
run("sync --prune")
show("feat-c", "git log --reverse --format=%s main..feat-c | tr '\\n' ' '")

# main moves on, or there would be nothing to replay onto the wrong parent.
def parent_renamed
  new_repo
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  setup("git checkout -q main"); commit("m.txt", "m1")
  setup("git checkout -q feat-b")
  yield
  run("sync")
  show("feat-b parent", "git config --get branch.feat-b.stackParent")
  show("feat-b", "git log --reverse --format=%s main..feat-b | tr '\\n' ' '")
end

section "sync follows a parent that was renamed, twice and amended since"
parent_renamed do
  setup("git branch -m feat-a feat-x && git branch -m feat-x feat-y")
  setup("git checkout -q feat-y && echo a2 > a.txt && git commit -qa --amend -m a2")
  setup("git checkout -q feat-b")
end

# feat-old was called feat-a before the feat-a that feat-b is on was made.
section "sync does not follow the name to a branch that had it before"
new_repo
gsq("create feat-a"); commit("old.txt", "old")
setup("git branch -m feat-a feat-old && git checkout -q main")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git branch -D feat-a")
run("sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "sync heals the children of a renamed parent when there is no reflog"
parent_renamed { setup("rm -rf .git/logs && git branch -m feat-a feat-x && rm -rf .git/logs") }
