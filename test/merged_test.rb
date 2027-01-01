# frozen_string_literal: true

# Branches whose work is already in the trunk: `sync` drops them from the stack
# instead of replaying them, and `drop` keeps their children's bases.

require_relative "support/helper"

# main -> feat-a -> feat-b -> feat-c, each rewriting f.txt so that replaying a
# merged one conflicts.
def stack
  new_repo
  commit("f.txt", "f0")
  gsq("create feat-a"); commit("f.txt", "a1"); commit("f.txt", "a2")
  gsq("create feat-b"); commit("f.txt", "b1"); commit("f.txt", "b2")
  gsq("create feat-c"); commit("c.txt", "c1")
end

# Land a branch on main the way each GitHub button does. main moves first, so
# nothing is a fast-forward.
def land(how, branch)
  setup("git checkout -q main")
  commit("#{how}-#{branch}.txt", "other")
  setup("git cherry-pick main..#{branch}") if how == "rebase"
  setup("git merge -q --no-ff --no-edit #{branch}") if how == "merge"
  setup("git merge -q --squash #{branch}") if how == "squash"
  setup("git commit -qm squash-#{branch}") if how == "squash"
end

def parents
  show("parents", "for b in feat-a feat-b feat-c; do echo \"$b:$(git config --get branch.$b.stackParent)\"; done | tr '\\n' ' '")
end

def commits(branch)
  show("#{branch} above main", "git log --format=%s main..#{branch} | tr '\\n' ' '")
end

section "sync drops a branch landed by a rebase merge"
stack
land("rebase", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync drops a branch landed by a squash merge"
stack
land("squash", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync drops a branch landed by a merge commit"
stack
land("merge", "feat-a")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

# The parent's local branch was moved up to main; the child still holds the old copies.
section "a merged child is not replayed onto a parent already moved to main"
stack
land("rebase", "feat-b")
commit("f.txt", "later")
setup("git branch -f feat-a main")
setup("git checkout -q feat-b")
run("sync")
parents
commits("feat-c")

section "a whole stack landed at once is dropped, wherever sync is run from"
stack
land("rebase", "feat-c")
run("sync")
parents
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# feat-b's squash rewrote what feat-a's left, so nothing about feat-a alone shows it.
section "branches squashed one after the other are all dropped"
stack
land("squash", "feat-a")
setup("git checkout -q feat-b -- f.txt")
setup("git commit -qm squash-feat-b")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "a squash the trunk has since changed is missed; skipping its commits recovers"
stack
land("squash", "feat-a")
commit("f.txt", "later")
setup("git checkout -q feat-c && git rebase -q --onto feat-a feat-b feat-c")
setup("git config branch.feat-c.stackParent feat-a")
setup("git config branch.feat-c.stackBase $(git rev-parse feat-a)")
setup("git branch -qD feat-b")
run("sync")
setup("git rebase --skip") while system("test -d #{$repo}/.git/rebase-merge")
setup("git checkout -q feat-c")
run("sync")
commits("feat-c")

section "a middle branch landed alone gives its children to its parent"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
gsq("create feat-c"); commit("c.txt", "c1")
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git cherry-pick feat-b")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "sync --prune deletes what it dropped, moving off the current branch"
stack
land("squash", "feat-b")
setup("git checkout -q feat-b")
run("sync --prune")
show("HEAD", "git branch --show-current")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

section "sync --prune keeps a branch another worktree holds"
stack
land("squash", "feat-a")
setup("git worktree add -q #{wt} feat-a")
setup("git checkout -q feat-c")
run("sync --prune")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

section "sync --prune keeps a branch it cannot move off, and says so"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main && git merge -q --no-ff -m land feat-a"); commit("a.txt", "a2")
setup("git checkout -q feat-a && echo edit | tee a.txt")
show("it says", "#{$gs} sync --prune 2>&1 | grep warning")
show("HEAD", "git branch --show-current")

# Its base still names the old main, so main's commits look like its own.
section "a standby branch moved up to main by hand is not taken for merged"
new_repo
gsq("create x-main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q main")
commit("m.txt", "m1"); commit("m.txt", "m2")
setup("git branch -f x-main main")
commit("m.txt", "m3")
setup("git checkout -q feat-a")
run("sync")
show("x-main parent", "git config --get branch.x-main.stackParent")

section "a branch with no commits yet is not taken for merged with its parent"
new_repo
commit("f.txt", "f0")
gsq("create feat-a"); commit("f.txt", "a1")
gsq("create feat-b")
gsq("create feat-c")
land("squash", "feat-a")
setup("git checkout -q feat-b")
run("sync")
parents
commits("feat-b")

section "neither is one holding only an empty commit"
new_repo
gsq("create feat-a")
setup("git commit -q --allow-empty -m start")
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git checkout -q feat-a")
run("sync")
parents

section "a partly landed branch is replayed as before"
stack
setup("git checkout -q main")
commit("m.txt", "m1")
setup("git cherry-pick feat-a~1")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "a finished branch with nothing of its own and a gone upstream is pointed out"
new_repo
add_origin
gsq("create feat-a"); setup("git push -q -u origin feat-a")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git push -q origin --delete feat-a")
run("sync")
parents

section "restack leaves a merged branch in the stack"
new_repo
gsq("create feat-a"); commit("a.txt", "a1")
land("squash", "feat-a")
setup("git checkout -q feat-a")
run("restack")
parents

# Re-anchored at the merge-base, feat-b would replay a1 and a2 and conflict.
section "drop of a merged branch keeps its children's bases"
stack
land("squash", "feat-a")
setup("git checkout -q feat-b")
run("drop feat-a")
parents
commits("feat-b")

section "drop of an unmerged branch still folds its commits into the child"
stack
setup("git checkout -q feat-b")
run("drop feat-a")
parents
commits("feat-b")

# Left without one, feat-b would be rebased with a1 and a2 as well, and conflict.
section "a child without a base gets the merged branch's tip"
stack
land("squash", "feat-a")
setup("git config --unset branch.feat-b.stackBase")
setup("git checkout -q feat-c")
run("sync")
parents
commits("feat-c")

section "and so it does from drop"
stack
land("squash", "feat-a")
setup("git config --unset branch.feat-b.stackBase")
run("drop feat-a")
commits("feat-b")

# feat-b landed with feat-a's first commit in it; a2 came later and is nowhere else.
section "a branch that moved on after its child was cut is not vouched for by it"
new_repo
commit("f.txt", "f0")
gsq("create feat-a"); commit("f.txt", "a1")
gsq("create feat-b"); commit("f.txt", "b1")
setup("git checkout -q feat-a"); commit("a.txt", "a2")
land("squash", "feat-b")
setup("git checkout -q feat-a")
run("sync")
parents
commits("feat-a")

section "a branch with no commits yet is not vouched for by a child that landed"
new_repo
commit("f.txt", "f0")
gsq("create feat-a"); commit("f.txt", "a1")
gsq("create feat-b")
gsq("create feat-c"); commit("f.txt", "c1")
land("squash", "feat-c")
setup("git checkout -q feat-b")
run("sync")
parents

section "nor is a standby branch moved up to main"
new_repo
gsq("create x-main")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git branch -f x-main main")
setup("git checkout -q x-main")
gsq("create feat-a"); commit("a.txt", "a1")
land("squash", "feat-a")
setup("git checkout -q x-main")
run("sync")
show("x-main parent", "git config --get branch.x-main.stackParent")
parents

# main and develop start level, so only the recorded parent tells them apart.
section "a stack is looked for in the trunk it is recorded on"
new_repo
setup("git branch develop")
gsq("init main develop")
setup("git checkout -q develop")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git checkout -q develop"); commit("d.txt", "d1")
setup("git merge -q --squash feat-a"); setup("git commit -qm squash-feat-a")
setup("git checkout -q feat-a")
run("sync")
parents

section "an orphan is looked for in the trunk its history rests on, and its children go there"
new_repo
setup("git checkout -q -b develop"); commit("d.txt", "d1")
gsq("init main develop")
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git config branch.feat-a.stackParent gone")
setup("git checkout -q develop"); commit("d.txt", "d2")
setup("git merge -q --squash feat-a"); setup("git commit -qm squash-feat-a")
setup("git checkout -q feat-b")
run("sync")
parents

section "sync --prune in an anchor leaves the pruned branch for the anchor"
new_repo
setup("git branch wt-x")
gsq("anchor wt-x")
setup("git checkout -q wt-x")
gsq("create feat-a"); commit("a.txt", "a1")
land("squash", "feat-a")
setup("git checkout -q feat-a")
run("sync --prune")
show("HEAD", "git branch --show-current")

# `<repo>-origin.git` as origin, main pushed, and stack.trunkUpstream on.
def upstream_repo
  new_repo
  add_pushed_origin
  setup("git config stack.trunkUpstream true")
end

section "with stack.trunkUpstream, a branch landed on the remote alone is dropped"
upstream_repo
gsq("create feat-a"); commit("a.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
land("squash", "feat-a")
setup("git push -q origin main && git reset -q --hard HEAD~2")
setup("git checkout -q feat-b")
run("sync")
parents

section "and a finished branch is measured against the remote's trunk"
upstream_repo
gsq("create feat-a"); commit("a.txt", "a1")
setup("git push -q -u origin feat-a && git push -q origin feat-a:main && git push -q origin --delete feat-a")
run("sync")
parents

section "a gone upstream alone does not make a branch finished, nor a trunk"
new_repo
setup("git init -q --bare -b other #{origin}")
setup("git remote add origin #{origin}")
setup("git push -q -u origin main")
gsq("create feat-a"); commit("a.txt", "a1")
setup("git push -q -u origin feat-a")
setup("git push -q origin --delete main feat-a && git fetch -q --prune")
run("sync")
setup("git checkout -q main")
run("sync")

section "a branch dropped by a sync is not also pointed out as finished"
new_repo
add_origin
gsq("create feat-a")
gsq("create feat-b"); commit("b.txt", "b1")
setup("git push -q -u origin feat-b && git push -q origin --delete feat-b")
land("merge", "feat-b")
setup("git checkout -q feat-a")
run("sync")
parents

section "a branch that was never pushed is not finished for want of commits"
new_repo
add_origin
gsq("create feat-a"); commit("a.txt", "a1")
setup("git push -q -u origin feat-a && git push -q origin --delete feat-a")
gsq("create feat-b main")
run("sync")

# main's own m1 is on origin/main as another commit, as a landed branch's would be.
section "a trunk is not itself taken for merged into its upstream"
upstream_repo
commit("m.txt", "m1")
setup("git checkout -q -b tmp HEAD~1"); commit("o.txt", "o1")
setup("git cherry-pick main"); setup("git push -q origin tmp:main")
setup("git checkout -q main && git branch -qD tmp")
run("sync --prune")
show("branches", "git branch --format='%(refname:short)' | tr '\\n' ' '")

# Both branches are looked up in one walk down from feat-b, unless it would give a wrong
# answer. Here feat-b has merged what main took from feat-a, so main has nothing left to
# compare feat-a with.
section "a branch landed by a rebase merge is found under one that merged main"
new_repo
commit("f.txt", "f0")
gsq("create feat-a"); commit("f.txt", "a1")
gsq("create feat-b"); commit("b.txt", "b1")
land("rebase", "feat-a")
setup("git checkout -q feat-b && git merge -q --no-edit main")
setup("git checkout -q main"); commit("f.txt", "later")
setup("git checkout -q feat-b")
run("sync")
show("parents", "for b in feat-a feat-b; do echo \"$b:$(git config --get branch.$b.stackParent)\"; done | tr '\\n' ' '")

# The base is older than where feat-a left main, with a merge commit of main's between.
section "a branch is not taken for merged when its base is from before a merge in main"
new_repo
commit("f.txt", "f0")
setup("git checkout -q -b side"); commit("s.txt", "s1")
setup("git checkout -q main"); commit("m.txt", "m1")
setup("git merge -q --no-ff --no-edit side && git branch -qD side")
gsq("create feat-a"); commit("f.txt", "a1")
setup("git config branch.feat-a.stackBase $(git rev-list --max-parents=0 main)")
land("rebase", "feat-a")
commit("f.txt", "later")
setup("git checkout -q feat-a")
run("sync")
show("feat-a's parent", "git config --get branch.feat-a.stackParent")

# As above without the merge commit. The base is then not among the commits walked, and
# only `git cherry` can tell.
section "a branch whose base is older than where it left main is still found merged"
new_repo
commit("f.txt", "f0"); commit("m.txt", "m1")
gsq("create feat-a"); commit("f.txt", "a1")
setup("git config branch.feat-a.stackBase $(git rev-list --max-parents=0 main)")
land("rebase", "feat-a")
commit("f.txt", "later")
setup("git checkout -q feat-a")
run("sync")
show("feat-a's parent", "git config --get branch.feat-a.stackParent || echo none")

# A git before 2.41 cannot answer for all the branches at once. Each is then asked about
# alone, in code that no other test reaches.
section "an older git finds the same branches merged"
git = `which git`.strip
setup("mkdir '#{$tmp}/old'")
setup("(printf '#!/bin/sh\\ncase \"$*\" in *ahead-behind*|*--stdin*) exit 129;; esac\\nexec \"%s\" \"$@\"\\n' '#{git}' > '#{$tmp}/old/git' && chmod +x '#{$tmp}/old/git')")
path = ENV.fetch("PATH", "")
%w[squash rebase merge].each do |how|
  stack
  land(how, "feat-b")
  setup("git checkout -q feat-c")
  ENV["PATH"] = "#{$tmp}/old:#{path}"
  run("sync")
  ENV["PATH"] = path
  parents
end
