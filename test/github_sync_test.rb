# frozen_string_literal: true

# github mode, the other way: asking GitHub to merge a stack, and `sync` taking
# in what GitHub did to it.
#
# test/support/fake-gh stands in for `gh`; a local bare repository is the
# remote, and a second clone plays GitHub rewriting branches server-side.

require_relative "support/helper"
require_relative "support/fake_gh"

# main -> feat-a -> feat-b in github mode, submitted: pull requests #1 and #2 in
# GitHub stack #3.
def submitted_stack
  new_repo
  ENV["FAKE_GH"] = new_dir
  add_pushed_origin
  gsq("create feat-a"); commit("a.txt", "a1")
  gsq("create feat-b"); commit("b.txt", "b1")
  gsq("mode github")
  gsq("submit")
  setup("rm -f \"$FAKE_GH/log\"")
end

# What GitHub does when #1 merges: squash feat-a onto main, rebase feat-b onto
# the new main and retarget it, delete feat-a's branch.
def github_merges_bottom
  setup("git clone -q #{origin} #{other}")
  setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
        "git merge -q --squash origin/feat-a && git commit -qm 'a1 (#1)' && git push -q origin main && " \
        "git checkout -q -b feat-b origin/feat-b && git rebase -q --onto main origin/feat-a && " \
        "git push -q -f origin feat-b && git push -q origin --delete feat-a)")
  fake("merge 1")
end

section "merge asks GitHub to merge the current branch's pull request, and returns"
submitted_stack
run("merge")
gh_calls

section "merge refuses while a branch up to here has unpushed commits"
submitted_stack
setup("git checkout -q feat-a"); commit("a2.txt", "a2")
setup("git checkout -q feat-b")
run("merge")

section "merge reports GitHub refusing it"
submitted_stack
fake("merge-status failed 'Required status check \"ci\" is failing'")
run("merge")

section "merge needs a github stack and a pull request"
submitted_stack
gsq("mode local")
run("merge")
gsq("mode github")
gsq("create feat-c"); commit("c.txt", "c1")
run("merge")

section "merge from a lower branch does not mind what is above it"
submitted_stack
commit("b2.txt", "b2")
setup("git checkout -q feat-a")
run("merge")

section "merge refuses a pushed branch with no pull request"
submitted_stack
gsq("create feat-c"); commit("c.txt", "c1")
setup("git config branch.feat-c.stackPushed $(git rev-parse feat-c)")
run("merge")

section "merge needs a branch of a stack, and gh"
submitted_stack
ENV["GIT_STACK_GH"] = "/nonexistent/gh"
run("merge")
ENV["GIT_STACK_GH"] = $fake
setup("git checkout -q main")
run("merge")

section "sync takes in a merge: drops the merged branch, follows GitHub's rebase"
submitted_stack
github_merges_bottom
run("sync")
show("feat-a parent (dropped)", "git config --get branch.feat-a.stackParent || echo none")
show("feat-a still a branch", "git rev-parse --verify --quiet refs/heads/feat-a >/dev/null && echo yes || echo no")
show("feat-b parent", "git config --get branch.feat-b.stackParent")
show("feat-b == origin/feat-b", 'test "$(git rev-parse feat-b)" = "$(git rev-parse origin/feat-b)" && echo yes || echo no')
show("feat-b stackPushed == tip", 'test "$(git config --get branch.feat-b.stackPushed)" = "$(git rev-parse feat-b)" && echo yes || echo no')
# `mode github` turned stack.trunkUpstream on, so the stack restacks onto, and
# its base is recorded at, the trunk GitHub merged into -- not the stale local main.
show("feat-b base == origin/main", 'test "$(git config --get branch.feat-b.stackBase)" = "$(git rev-parse origin/main)" && echo yes || echo no')
run("tree")

section "sync leaves a branch with unpushed commits, and the branches above it"
submitted_stack
gsq("create feat-c"); commit("c.txt", "c1")
gsq("submit")
github_merges_bottom
setup("git checkout -q feat-b"); commit("b2.txt", "b2")
run("sync")
show("feat-b behind origin/feat-b", "git rev-list --count feat-b..origin/feat-b")
show("feat-c parent", "git config --get branch.feat-c.stackParent")

section "sync moves a branch checked out in another worktree from there"
submitted_stack
github_merges_bottom
setup("git checkout -q feat-a")
setup("git worktree add -q #{wt} feat-b")
run("sync")
show("worktree HEAD == origin/feat-b", "test \"$(git -C #{wt} rev-parse HEAD)\" = \"$(git rev-parse origin/feat-b)\" && echo yes || echo no")

section "sync does not restack a github stack onto a trunk that moved"
submitted_stack
setup("git checkout -q main"); commit("m.txt", "m2")
setup("git checkout -q feat-b")
run("sync")
show("feat-a behind main", "git rev-list --count feat-a..main")

section "sync fetches each remote once"
submitted_stack
# Every fetch from origin runs its upload-pack; this one counts them first.
setup("printf '#!/bin/sh\\necho fetch >> #{$repo}-fetches\\nexec git-upload-pack \"$@\"\\n' > #{$repo}-upload-pack && " \
      "chmod +x #{$repo}-upload-pack && git config remote.origin.uploadpack #{$repo}-upload-pack")
run("sync")
show("fetches from origin", "wc -l < #{$repo}-fetches | tr -d ' '")

section "sync takes in two merges at once, giving what is left to the trunk"
submitted_stack
gsq("create feat-c"); commit("c.txt", "c1")
gsq("submit")
fake("merge 1")
fake("merge 2")
run("sync")
show("feat-b parent (dropped)", "git config --get branch.feat-b.stackParent || echo none")
show("feat-c parent", "git config --get branch.feat-c.stackParent")

section "sync skips a github stack whose remote cannot be fetched, and fails"
submitted_stack
setup("git config remote.origin.url #{$repo}-gone.git")
run("sync")

section "sync fetches a github stack's remote when no trunk has it"
submitted_stack
setup("git config stack.trunkUpstream false")
run("sync")
setup("git config remote.origin.url #{$repo}-gone.git")
run("sync")

section "sync skips a github stack that has no remote"
submitted_stack
setup("git remote remove origin")
run("sync")

section "sync leaves a branch that is not on the remote, and goes on with the rest"
submitted_stack
gsq("create feat-c"); commit("c.txt", "c1")
gsq("submit")
setup("git push -q origin --delete feat-b")
setup("git fetch -q --prune origin")
setup("rm -f \"$FAKE_GH/log\"")
run("sync")
gh_calls

section "sync takes in a remote tip that contains the local commits"
submitted_stack
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "git checkout -q feat-b && echo c > c.txt && git add c.txt && git commit -qm c1 && " \
      "echo d > d.txt && git add d.txt && git commit -qm d1 && git push -q origin feat-b)")
# Local feat-b moves one of the two commits up by hand, so it is no longer what
# git-stack pushed, but the remote tip still contains it.
setup("git fetch -q origin && git reset -q --hard origin/feat-b~1")
run("sync")
show("feat-b == origin/feat-b", 'test "$(git rev-parse feat-b)" = "$(git rev-parse origin/feat-b)" && echo yes || echo no')

section "sync skips a branch whose worktree is busy, and the branches above it"
submitted_stack
gsq("create feat-c"); commit("c.txt", "c1")
gsq("submit")
github_merges_bottom
setup("git checkout -q feat-c")
setup("git worktree add -q #{wt} feat-b")
setup("(echo dirty >> #{wt}/file.txt)")
run("sync")
show("feat-b behind origin/feat-b", "git rev-list --count feat-b..origin/feat-b")
show("worktree change kept", "tail -1 #{wt}/file.txt")

section "sync moves the current branch's files along with it"
submitted_stack
# A new file, so that moving the ref alone would leave the worktree behind.
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "git checkout -q feat-b && echo n1 > n.txt && git add n.txt && git commit -qm n1 && git push -q origin feat-b)")
run("sync")
show("n.txt", "cat n.txt")
show("uncommitted after the move", "git status --porcelain | wc -l | tr -d ' '")

section "sync does not overwrite an untracked file in the way of the remote tip"
submitted_stack
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "git checkout -q feat-b && echo theirs > n.txt && git add n.txt && git commit -qm n1 && git push -q origin feat-b)")
setup("(echo mine > n.txt)")
# Not `run`: the reason it prints is git's own wording, with a SHA in it.
gsq("sync")
show("n.txt", "cat n.txt")
show("feat-b behind origin/feat-b", "git rev-list --count feat-b..origin/feat-b")

section "sync records a base below the parent when the remote tip is not on it"
submitted_stack
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "echo m > m.txt && git add m.txt && git commit -qm m2 && git push -q origin main)")
# Not what it should record, or an untouched base would pass, and not on feat-a, or it
# would be worth keeping.
setup("git config branch.feat-a.stackBase $(git rev-parse feat-b)")
run("sync")
show("feat-a base == merge-base", 'test "$(git config --get branch.feat-a.stackBase)" = "$(git merge-base feat-a origin/main)" && echo yes || echo no')

# Two commits on feat-a, the second over the first: replayed along with feat-b's, they
# conflict.
section "sync keeps a base that GitHub's rewrite of the parent left behind"
new_repo
ENV["FAKE_GH"] = new_dir
add_pushed_origin
gsq("create feat-a"); commit("a.txt", "a1"); commit("a.txt", "a2")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("mode github")
gsq("submit")
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "git checkout -q feat-a && echo a3 > a.txt && git commit -qa --amend -m a2-amended && git push -q -f origin feat-a)")
run("sync")
run("restack")
show("feat-b's own commits", "git log --format=%s feat-a..feat-b")

# GitHub retargets and rebases what is above a merged pull request only after the merge.
section "sync between GitHub's merge and its rebase keeps the merged commits out"
submitted_stack
setup("git checkout -q feat-a"); commit("a.txt", "a2")
gsq("restack")
setup("git checkout -q feat-b")
gsq("submit")
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "git merge -q --squash origin/feat-a && git commit -qm 'a (#1)' && git push -q origin main)")
fake("merge 1")
run("sync")
run("restack")
show("feat-b's own commits", "git log --format=%s origin/main..feat-b")

section "sync records the trunk commit GitHub merged into a branch as its base"
submitted_stack
setup("git clone -q #{origin} #{other}")
setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
      "echo m > m.txt && git add m.txt && git commit -qm m2 && git push -q origin main && " \
      "git checkout -q feat-a && git merge -q --no-edit main && git push -q origin feat-a && " \
      "git checkout -q main && echo n > n.txt && git add n.txt && git commit -qm m3 && git push -q origin main)")
run("sync")
show("feat-a base", "git log -1 --format=%s $(git config --get branch.feat-a.stackBase)")

section "sync gives a github stack whose parent is gone to the trunk"
submitted_stack
setup("git config branch.feat-a.stackParent gone")
run("sync")
show("feat-a parent", "git config --get branch.feat-a.stackParent")

section "the trunk it goes to is the one its history rests on"
submitted_stack
setup("git branch develop feat-a")
gsq("init main develop")
setup("git branch -D feat-a")
run("sync")
show("feat-b parent", "git config --get branch.feat-b.stackParent")

section "uncommitted changes do not stop a sync that has only a github stack to look at"
submitted_stack
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git push -q origin main")
setup("git checkout -q feat-b && echo edit | tee b.txt")
run("sync")

# local-a and pushed-b, both on the anchor wt-x, with pushed-b in github mode and
# checked out. On the remote, main has moved on and pushed-b was rebased onto it, so a
# sync replays local-a, then takes in pushed-b.
def github_stack_beside_a_replayed_one
  new_repo
  ENV["FAKE_GH"] = new_dir
  add_pushed_origin
  setup("git branch wt-x")
  gsq("anchor wt-x")
  setup("git checkout -q wt-x")
  gsq("create local-a"); commit("a.txt", "a1")
  setup("git checkout -q wt-x")
  gsq("create pushed-b"); commit("b.txt", "b1")
  gsq("mode github")
  gsq("submit")
  setup("git clone -q #{origin} #{other}")
  setup("(cd #{other} && git config user.email gh@example.com && git config user.name GitHub && " \
        "echo m1 > m.txt && git add m.txt && git commit -qm m1 && git push -q origin main && " \
        "git checkout -q pushed-b && git rebase -q main && " \
        "echo theirs > n.txt && git add n.txt && git commit -qm n1 && git push -q -f origin pushed-b)")
end

def where_both_are
  show("HEAD", "git branch --show-current")
  show("local-a", "git log --format=%s local-a | tr '\\n' ' '")
  show("pushed-b", "git log --format=%s pushed-b | tr '\\n' ' '")
end

section "sync moves the current branch, not the one it replayed before it"
github_stack_beside_a_replayed_one
run("sync")
where_both_are
show("status", "git status --short")

section "a file in the way of the current branch's remote tip, after a replay"
github_stack_beside_a_replayed_one
setup("(echo mine > n.txt)")
# Not `run`: the reason it prints is git's own wording.
gsq("sync")
where_both_are
show("n.txt", "cat n.txt")

section "sync that drops a merged branch still takes in the github stack beside it"
submitted_stack
setup("git checkout -q main && git branch -D feat-a")
gsq("create solo"); commit("s.txt", "s1")
setup("git checkout -q main && git merge -q --squash solo && git commit -qm solo && git push -q origin main")
setup("git checkout -q solo")
run("sync")

section "sync asks GitHub for the owner once, however many github stacks it updates"
submitted_stack
setup("git branch wt main")
gsq("anchor wt")
%w[x y].each do |name|
  gsq("create #{name} wt"); commit("#{name}.txt", name)
  gsq("mode github")
  gsq("submit")
end
setup("git checkout -q wt && rm -f \"$FAKE_GH/log\"")
run("sync")
gh_calls
